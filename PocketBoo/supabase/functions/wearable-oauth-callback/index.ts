// GET ?code=…&state=…  (redirect target registered with WHOOP/Oura; no JWT)
// Validates single-use state, exchanges the code, stores encrypted tokens,
// runs a first sync, then bounces back to the app via pocketboo://oauth-complete.
import { encrypt } from "../_shared/crypto.ts";
import { adminClient, appCallback, redirectUri } from "../_shared/http.ts";
import { providerFor } from "../_shared/providers/index.ts";
import { syncUser } from "../_shared/sync.ts";

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const state = url.searchParams.get("state");
  const code = url.searchParams.get("code");
  const providerError = url.searchParams.get("error");
  const admin = adminClient();

  if (!state) return appCallback({ result: "error", reason: "Missing state." });

  // Consume the state exactly once.
  const { data: row } = await admin.from("oauth_states").delete().eq("state", state)
    .select("user_id, provider, created_at").maybeSingle();
  if (!row) return appCallback({ result: "error", reason: "This link expired. Please try connecting again." });
  const provider = row.provider as string;
  if (Date.now() - new Date(row.created_at).getTime() > 10 * 60 * 1000) {
    return appCallback({ provider, result: "error", reason: "This link expired. Please try connecting again." });
  }
  if (providerError || !code) {
    return appCallback({ provider, result: "error", reason: "Connection was cancelled." });
  }

  const adapter = providerFor(provider)!;
  try {
    const tokens = await adapter.exchangeCode(code, redirectUri());
    const { error: credError } = await admin.from("wearable_credentials").upsert({
      user_id: row.user_id,
      provider,
      access_token_enc: await encrypt(tokens.accessToken),
      refresh_token_enc: tokens.refreshToken ? await encrypt(tokens.refreshToken) : null,
      expires_at: tokens.expiresAt?.toISOString() ?? null,
      scope: tokens.scope,
      updated_at: new Date().toISOString(),
    });
    if (credError) throw credError;
    const { error: connError } = await admin.from("wearable_connections").upsert(
      { user_id: row.user_id, provider, connected: true, status: "connected", last_error: null },
      { onConflict: "user_id,provider" },
    );
    if (connError) throw connError;
  } catch (e) {
    console.error("oauth callback failed", e);
    return appCallback({ provider, result: "error", reason: "Couldn't finish connecting. Please try again." });
  }

  try {
    await syncUser(admin, row.user_id);
  } catch (e) {
    console.error("initial sync failed", e); // connection still succeeded
  }
  return appCallback({ provider, result: "success" });
});
