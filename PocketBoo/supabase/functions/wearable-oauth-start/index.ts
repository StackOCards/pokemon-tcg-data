// POST { provider: "whoop" | "oura" }  (user JWT required)
// → { authorize_url }  The app opens it in ASWebAuthenticationSession.
import { randomToken } from "../_shared/crypto.ts";
import { adminClient, corsHeaders, errorJson, json, redirectUri, userFromRequest } from "../_shared/http.ts";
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

  // Housekeeping: drop stale states, then mint a fresh single-use one.
  await admin.from("oauth_states").delete().lt("created_at", new Date(Date.now() - 15 * 60 * 1000).toISOString());
  const state = randomToken(24);
  const { error } = await admin.from("oauth_states").insert({ state, user_id: user.id, provider: adapter.id });
  if (error) return errorJson("Couldn't start connection — create your creature first.", 400);

  try {
    return json({ authorize_url: adapter.authorizeUrl(state, redirectUri()) });
  } catch (e) {
    console.error(e);
    return errorJson(`${adapter.id.toUpperCase()} isn't configured on the server yet.`, 503);
  }
});
