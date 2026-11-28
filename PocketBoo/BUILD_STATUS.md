# PocketBoo — Build Status

_Last updated: 2026-11-28 (first build session)_

## ⚠️ Read this first: how this was built

The first session ran in a **Linux container with no Xcode or Swift compiler**. That means:

- ✅ **Verified by running it:** Supabase schema + RLS (46 checks on real Postgres 16), Edge Function logic (10 Node tests), sprite pipeline (art rendered and visually reviewed), project file structure (parsed, all object references resolve).
- ⚠️ **Not yet compiled:** All Swift (app, widget, tests). It was written against iOS 17 / Swift 5 mode and checked by a separate review pass for compile errors, but **the first ⌘B in Xcode is the real test.** Expect a small number of fix-ups.
- ⚠️ **Not yet run on device:** widget install, App Group sharing, timeline reloads, background refresh, OAuth sheet.

The first job of the next session (on a Mac) is: open the project, build, fix anything that breaks, run ⌘U, run on an iPhone, add the widget.

## Completed

### iOS app (SwiftUI, iOS 17+)
- Project: app + widget extension + unit tests, App Group entitlements, URL scheme `pocketboo://`, background refresh registration. Bundle IDs and team set in one place (`Config/Base.xcconfig`).
- Onboarding (8 steps): welcome → choose creature → name → account or demo → invite partner → connect wearable → enable sharing → widget setup. Wearable auth comes after the user understands the product. Demo mode is available from the start.
- Home: partner's creature in its scene, status headline + message, status badge, honest freshness ("Updated 2 min ago" / "Last seen 3 hr ago"), data source, refresh error banner, pull-to-refresh sync, invite/empty states.
- Together: shared room (day/night window) with both creatures in their current poses, floating heart, **Send a Hug** with haptics and a heart burst; incoming-hug banner.
- Settings: creature editor, partner (unlink with confirmation / cancel invite), sharing master switch + per-category controls, wearables (connect/disconnect/sync), notification preferences, account (sign in/out, simulated status), widget guide, reset.
- Demo mode: simulated partner "Sunny" driven through the real pipeline (mock observations → StatusResolver → snapshot). Developer switcher for all six statuses, stale data, and paused sharing. Demo partner hugs back. Labelled "Simulated"/"DEMO" everywhere.
- Live mode: email/password auth (Supabase GoTrue), profile sync, invites, accept, unlink, sharing, hugs, simulated status, wearable OAuth via `ASWebAuthenticationSession`. Session in Keychain; nothing sensitive in the App Group.
- Design system: centralized colors (light + dark), spacing (8-pt), radii, typography (SF Pro Rounded), reusable components.
- Local notifications for partner wakes / starts a workout / sends a hug (configurable; never for stress).

### Widget (WidgetKit)
- Small and medium families showing the **partner's** creature, status, message, last-updated time.
- Stale handling: timeline entries pre-computed at the 15 min / 60 min / 12 h thresholds so copy turns past-tense without needing the app. Paused sharing, no partner and missing data all have their own states.
- Tapping opens the app (`pocketboo://home`). Reads only a sanitized App Group snapshot.

### Characters
- Six original species (Bun, Bloop, Mochi, Boo, Pip, Sprout) × 7 poses (idle, awake, sleeping, exercising, recovering, stressed, unknown) × 9 color variants, generated from one script so proportions never drift between poses.
- Peonies & lilies as the signature visual identity: generated flower art (peony, lily, buds, stems, bouquet), flower beds in every scene, idle pose holds a peony, peony-print blankets, bouquet in the Together room, peony wordmark (`BrandMark`) in app + widgets, Peony/Lily creature colors, flowers on the app icon. See docs/BRAND.md.
- PNG export in the requested `Assets/Characters/<Species>/<id>_<pose>.png` layout under `Art/`, plus contact sheets and the app icon.

### Backend (Supabase)
- Schema: profiles, relationships, wearable_connections, wearable_credentials, oauth_states, partner_statuses, sharing_preferences, partner_interactions — with check constraints, one-active-relationship guarantees, and defaults (sharing OFF; recovery/stress categories OFF).
- RLS on every table; credentials and OAuth state are invisible to all client roles. RPCs: `create_invite`, `accept_invite`, `unlink_partner`, `send_interaction` (rate-limited), `mark_interactions_read`, `set_simulated_status` (refused while a wearable is connected), `get_dashboard` (security invoker, so RLS decides what's visible).
- Edge Functions: `wearable-oauth-start`, `wearable-oauth-callback` (single-use state, AES-GCM token encryption), `wearable-sync` (user or cron), `wearable-disconnect` (revoke + delete + reset status).
- Provider adapters for WHOOP (v2) and Oura (v2) behind one interface; pure mappers; status engine shared in spirit with the Swift `StatusResolver` (same rules, same thresholds, both tested).

## Incomplete / not started

| Item | Notes |
|---|---|
| First Xcode build + device test | See top of this file. |
| Real WHOOP/Oura end-to-end | Code is complete but untested against live APIs (needs approved developer apps + credentials). Endpoint shapes should be re-checked against current docs. |
| APNs push | Notifications are local only (fire when the app refreshes in foreground/background). Server-side push for hugs/wake-ups needs an APNs key, a `device_tokens` table and a DB-webhook → Edge Function. |
| Provider webhooks | WHOOP/Oura webhooks → `wearable-sync` would make updates near-real-time. |
| Sign in with Apple | Email/password only for the MVP. |
| Realtime | App polls every 60 s in foreground; Supabase Realtime could push partner changes. |
| Widget tinted/clear rendering (iOS 18+) | Not tuned; sprites may render as flat tint in tinted mode. |
| Large "both together" widget, Live Activities | Deferred per brief. |
| Accessibility pass | VoiceOver labels on key views; Dynamic Type via text styles. Needs a real audit, esp. widget at large type sizes. |

## Known issues / risks

- **Uncompiled Swift** — see above.
- WHOOP has no live "asleep now" signal; WHOOP users read as "off the radar" overnight and "awake" once the sleep posts. Documented in-app (wearable card) and in docs/WEARABLES.md.
- Widget freshness depends on iOS granting reloads; timestamps are always shown so users can judge.
- `create_invite` codes don't expire (they're single-use and cancelable). Consider a 7-day expiry.
- Notification for "partner woke up" requires the app to refresh after the change (foreground poll or background task); delivery is best-effort until APNs exists.

## Required credentials

| Credential | Needed for | Where it goes |
|---|---|---|
| Apple Developer account (Team ID) | Device install, App Group | `Config/Base.xcconfig` or Xcode signing |
| Supabase project URL + anon key | Live mode | `Config/Secrets.xcconfig` (git-ignored) |
| `TOKEN_ENCRYPTION_KEY`, `CRON_SECRET` | Wearables | `supabase secrets set` |
| WHOOP client ID/secret | WHOOP | `supabase secrets set` |
| Oura client ID/secret | Oura | `supabase secrets set` |
| APNs auth key (.p8) | Future remote push | Not wired yet |

## How to test

1. **Server logic (any machine):**
   - `./tools/db/run_rls_tests.sh` → expect `✅ all RLS tests passed` (needs Postgres 15+ binaries).
   - `node --experimental-strip-types --test supabase/tests/edge.test.ts` → 10 passing (Node 22+).
2. **iOS unit tests:** open in Xcode → ⌘U.
3. **Demo end-to-end (one phone):** run → onboarding → *Explore in demo mode* → pair with Sunny → finish → add small + medium widgets → use the Home status simulator; confirm the widget follows, "Simulate stale data" turns it past tense with the grey palette, "Partner is sharing" off shows "Sharing is paused".
4. **Live pairing (two phones / phone + simulator):** set up Supabase (README) → A creates account + invite → B accepts → each enables sharing → B: *Settings → Account → Set my status (simulated) → Sleeping* → A's Home and widget show B sleeping, labelled Simulated → A sends a hug → B gets the banner.
5. **Privacy:** B toggles *Share my status* off → A sees "Sharing is paused" after refresh; B hides "Sleep & wake-ups" → A sees "Waiting for an update" while B is sleeping; A unlinks → both lose access immediately (verified in the RLS suite).
6. **Wearable (with credentials):** deploy functions + secrets, register redirect URI, connect from Settings → Wearables → confirm `wearable_connections.status = connected` and a status row with `source = whoop|oura`; disconnect → status resets to unknown.
