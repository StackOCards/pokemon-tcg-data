// POST { provider }  (user JWT) — revoke at the provider, delete our tokens,
// mark disconnected, and stop showing a status derived from that provider.
import { decrypt } from "../_shared/crypto.ts";
import { adminClient, corsHeaders, errorJson, json, userFromRequest } from "../_shared/http.ts";
import { providerFor } from "../_shared/providers/index.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorJson("Method not allowed", 405);
  const admin = adminClient();
  const user = await userFromRequest(req, admin);
  if (!user) return errorJson("Not signed in", 401);

  const { provider } = await req.json().catch(() => ({}));
  const adapter = providerFor(provider);
  if (!adapter) return errorJson("Unsupported provider");

  const { data: cred } = await admin.from("wearable_credentials").select("access_token_enc")
    .eq("user_id", user.id).eq("provider", adapter.id).maybeSingle();
  if (cred) {
    try {
      await adapter.revoke(await decrypt(cred.access_token_enc));
    } catch (e) {
      console.warn("revoke failed (continuing):", e instanceof Error ? e.message : e);
    }
  }
  await admin.from("wearable_credentials").delete().eq("user_id", user.id).eq("provider", adapter.id);
  await admin.from("wearable_connections")
    .update({ connected: false, status: "disconnected", last_error: null })
    .eq("user_id", user.id).eq("provider", adapter.id);
  await admin.from("partner_statuses")
    .update({ status: "unknown", confidence: null, source: null, observed_at: null, updated_at: new Date().toISOString() })
    .eq("user_id", user.id).eq("source", adapter.id);

  return json({ ok: true });
});
