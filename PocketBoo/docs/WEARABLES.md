# Wearable integrations (WHOOP & Oura)

Both providers are supported architecturally from day one, for either partner. Nothing hardcodes "partner A = WHOOP". A person can even connect both; their observations are merged before a status is resolved.

## How the pieces fit

```
App (Settings → Wearables)
  └─ POST functions/v1/wearable-oauth-start {provider}     (user JWT)
       → inserts single-use oauth_states row, returns authorize_url
  └─ ASWebAuthenticationSession opens authorize_url
Provider consent screen
  └─ redirects to functions/v1/wearable-oauth-callback?code&state
       → consumes state (≤10 min, single use), exchanges code,
         AES-GCM encrypts tokens into wearable_credentials,
         marks wearable_connections.connected, runs a first sync,
         302 → pocketboo://oauth-complete?provider=…&result=success
Scheduler (pg_cron) every 10 min
  └─ POST functions/v1/wearable-sync with x-cron-secret
       → for each connected user: refresh token if needed → fetch → map
         → resolve status → upsert partner_statuses
App pull-to-refresh
  └─ POST functions/v1/wearable-sync (user JWT) → syncs just that user
Disconnect
  └─ POST functions/v1/wearable-disconnect {provider}
       → revoke at provider, delete tokens, mark disconnected,
         reset status if it came from that provider
```

Provider-specific code lives only in `supabase/functions/_shared/providers/{whoop,oura}.ts`. Each exports an adapter (OAuth + fetch) and a **pure mapper** (`mapWhoop`, `mapOura`) that is unit tested without network access.

## WHOOP

- Developer portal: https://developer.whoop.com — create an app, add the redirect URI.
- Scopes requested: `offline read:sleep read:workout read:recovery read:cycles` (`offline` is required for a refresh token).
- Endpoints used (API v2): `/developer/v2/activity/sleep`, `/developer/v2/activity/workout`, `/developer/v2/recovery`, revoke via `DELETE /developer/v2/user/access`.
- Mapping: sleeps → sessions (unscorable skipped), workouts → sessions, latest scored recovery → `recovery` with low threshold 34 (WHOOP's red zone).
- **Limitation:** WHOOP creates a sleep record after the sleep is processed (after waking). There is no live "asleep now" signal, so overnight a WHOOP user usually shows *off the radar*, then *awake* once the sleep posts. That's honest, not a bug.
- **Enhancement:** WHOOP webhooks (`sleep.updated`, `workout.updated`, `recovery.updated`) could call `wearable-sync` for that user for near-real-time updates. Not built yet.

## Oura

- Developer portal: https://cloud.ouraring.com/oauth/applications — create an OAuth app, add the redirect URI.
- Scopes requested: `daily heartrate workout session`.
- Endpoints used (API v2 `usercollection`): `sleep`, `workout`, `daily_readiness`, `daily_stress`, `heartrate`; revoke via `https://api.ouraring.com/oauth/revoke`.
- Mapping: sleeps (excluding `deleted`/`rest`), workouts, latest readiness → `recovery` with low threshold 60 ("pay attention"), today's `day_summary = stressful` → high stress, latest heart-rate sample `source` → context (sleep/awake/rest/workout/live).
- **Limitation:** data reaches Oura's cloud when the ring syncs with the phone app, so updates can lag minutes to hours. Readiness and stress are daily summaries.

> API details above reflect the public docs as understood when this was written. Re-check scopes and endpoint shapes against the live docs when your developer apps are approved; the mappers are the only place that needs to change.

## Rate limits

A sync makes 3 WHOOP calls or 5 Oura calls. At a 10-minute schedule that's ~430–720 calls/user/day, comfortably inside both providers' published limits for a two-person app. A 429 marks the connection `error` for that run without touching the stored status.

## Scheduling the sync (pg_cron + pg_net)

Enable the `pg_cron` and `pg_net` extensions (Dashboard → Database → Extensions), then run in the SQL editor, substituting your values. Store the secret in Vault rather than inline if you prefer.

```sql
select cron.schedule(
  'pocketboo-wearable-sync',
  '*/10 * * * *',
  $$
  select net.http_post(
    url := 'https://<project-ref>.supabase.co/functions/v1/wearable-sync',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', '<CRON_SECRET>'),
    body := '{}'::jsonb
  );
  $$
);
```

## Failure behaviour (by design)

- Provider down / rate limited → connection marked `error` with a friendly message; **status row untouched**, so its `updated_at` ages and every client shows it as stale.
- Refresh token rejected → connection `error`: "Please reconnect — access expired."
- No connected wearable and no simulated status → `unknown`.
- Production never falls back to fake data. Simulated status exists only as an explicit, labelled action, and the database refuses it while a real wearable is connected.
