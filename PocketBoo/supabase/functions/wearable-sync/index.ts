// POST {}  Two callers:
//  * the app (user JWT)          → sync just that user
//  * the scheduler (x-cron-secret) → sync every connected user
import { adminClient, corsHeaders, errorJson, json, userFromRequest } from "../_shared/http.ts";
import { syncUser } from "../_shared/sync.ts";

const BATCH = 5;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorJson("Method not allowed", 405);
  const admin = adminClient();

  const cronSecret = Deno.env.get("CRON_SECRET");
  if (cronSecret && req.headers.get("x-cron-secret") === cronSecret) {
    const { data, error } = await admin.from("wearable_connections").select("user_id").eq("connected", true);
    if (error) return errorJson("Lookup failed", 500);
    const users = [...new Set((data ?? []).map((r) => r.user_id as string))];
    let ok = 0;
    for (let i = 0; i < users.length; i += BATCH) {
      const results = await Promise.allSettled(users.slice(i, i + BATCH).map((u) => syncUser(admin, u)));
      ok += results.filter((r) => r.status === "fulfilled").length;
    }
    return json({ ok: true, users: users.length, synced: ok });
  }

  const user = await userFromRequest(req, admin);
  if (!user) return errorJson("Not signed in", 401);
  try {
    const result = await syncUser(admin, user.id);
    return json({ ok: true, status: result.status ?? null, failed: result.failed });
  } catch (e) {
    console.error(e);
    return errorJson("Sync failed", 500);
  }
});
