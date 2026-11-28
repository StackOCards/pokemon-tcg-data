// Fetch → normalize → resolve → persist, for one user.
// On provider failure we DO NOT write a status: the last real status keeps
// its old updated_at, so every client shows it as aging/stale. Never fake.

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { decrypt, encrypt } from "./crypto.ts";
import { providerFor } from "./providers/index.ts";
import { type ProviderId, ReauthorizationRequired } from "./providers/types.ts";
import { mergeObservations, type Observations, resolveStatus } from "./status-engine.ts";

export interface SyncResult {
  userId: string;
  status?: string;
  synced: ProviderId[];
  failed: { provider: ProviderId; reason: string }[];
}

async function validAccessToken(admin: SupabaseClient, userId: string, provider: ProviderId): Promise<string> {
  const adapter = providerFor(provider)!;
  const { data: cred, error } = await admin
    .from("wearable_credentials")
    .select("access_token_enc, refresh_token_enc, expires_at")
    .eq("user_id", userId).eq("provider", provider).maybeSingle();
  if (error) throw error;
  if (!cred) throw new ReauthorizationRequired("No stored credentials.");

  const expiresAt = cred.expires_at ? new Date(cred.expires_at) : null;
  if (expiresAt && expiresAt.getTime() - Date.now() > 2 * 60 * 1000) {
    return await decrypt(cred.access_token_enc);
  }
  if (!cred.refresh_token_enc) {
    if (!expiresAt) return await decrypt(cred.access_token_enc);
    throw new ReauthorizationRequired();
  }
  // Refresh (providers may rotate the refresh token — always store the new one).
  const tokens = await adapter.refresh(await decrypt(cred.refresh_token_enc));
  await admin.from("wearable_credentials").update({
    access_token_enc: await encrypt(tokens.accessToken),
    refresh_token_enc: tokens.refreshToken ? await encrypt(tokens.refreshToken) : cred.refresh_token_enc,
    expires_at: tokens.expiresAt?.toISOString() ?? null,
    updated_at: new Date().toISOString(),
  }).eq("user_id", userId).eq("provider", provider);
  return tokens.accessToken;
}

export async function syncUser(admin: SupabaseClient, userId: string, now = new Date()): Promise<SyncResult> {
  const result: SyncResult = { userId, synced: [], failed: [] };
  const { data: conns, error } = await admin
    .from("wearable_connections").select("provider").eq("user_id", userId).eq("connected", true);
  if (error) throw error;
  if (!conns?.length) return result;

  const perProvider: Observations[] = [];
  for (const { provider } of conns as { provider: ProviderId }[]) {
    const adapter = providerFor(provider);
    if (!adapter) continue;
    try {
      const token = await validAccessToken(admin, userId, provider);
      perProvider.push(await adapter.fetchObservations(token, now));
      result.synced.push(provider);
      await admin.from("wearable_connections")
        .update({ status: "connected", last_synced_at: now.toISOString(), last_error: null })
        .eq("user_id", userId).eq("provider", provider);
    } catch (e) {
      const reauth = e instanceof ReauthorizationRequired;
      const reason = reauth ? "Please reconnect — access expired." : "Temporarily couldn't reach the provider.";
      console.error(`sync ${provider} for ${userId} failed:`, e instanceof Error ? e.message : e);
      result.failed.push({ provider, reason });
      await admin.from("wearable_connections")
        .update({ status: "error", last_error: reason })
        .eq("user_id", userId).eq("provider", provider);
    }
  }
  if (perProvider.length === 0) return result;

  const resolution = resolveStatus(now, mergeObservations(now, perProvider));
  // Attribute the status to the provider whose own evidence supports it.
  const source = perProvider.find((o) => resolveStatus(now, o).status === resolution.status)?.provider
    ?? perProvider[0].provider;

  const { error: upsertError } = await admin.from("partner_statuses").upsert({
    user_id: userId,
    status: resolution.status,
    confidence: resolution.confidence,
    source,
    observed_at: resolution.observedAt?.toISOString() ?? null,
    updated_at: now.toISOString(),
  });
  if (upsertError) throw upsertError;
  result.status = resolution.status;
  return result;
}
