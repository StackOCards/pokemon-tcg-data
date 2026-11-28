# PocketBoo ♡

A private, two-person iPhone app. Each partner picks a tiny pixel creature; that creature lives on the **other** person's home screen and naps, waves, gets the zoomies or takes it easy depending on its owner's WHOOP or Oura data. Its world is a little garden of **peonies and lilies**, PocketBoo's signature flowers (see [docs/BRAND.md](docs/BRAND.md)).

![Widget mockup](docs/mockups/widgets.png)

![All six creatures in every pose](Art/preview_sheet.png)

> Status: weekend MVP. See [BUILD_STATUS.md](BUILD_STATUS.md) for exactly what works, what's been verified, and what's left.

---

## What's in here

```
PocketBoo/
├── PocketBoo.xcodeproj         Xcode project (app + widget + tests; Xcode 16+ synced folders)
├── project.yml                 XcodeGen fallback spec (only if the .xcodeproj misbehaves)
├── Config/                     xcconfig, Info.plists, entitlements (App Group)
├── PocketBoo/                  App target
│   ├── App/                    App entry, AppModel (state + intents), router, root view
│   ├── Features/               Onboarding · Home · Together · Settings
│   ├── DesignSystem/Components Buttons, cards, badges, widget preview, connection card
│   ├── Data/                   PocketBooDataSource protocol, DemoDataSource, LiveDataSource
│   ├── Backend/                Tiny Supabase client (auth, PostgREST, functions), Keychain
│   ├── StatusEngine/           StatusResolver + rules (mirrors the server engine)
│   ├── Wearables/              Provider protocol, mock provider, WHOOP/Oura client notes
│   └── Services/               Widget bridge, background refresh, local notifications
├── Shared/                     Compiled into BOTH app and widget
│   ├── Models/                 PartnerStatus, snapshots, freshness, StatusPresentation
│   ├── Characters/             Creature model, sprite renderer, scene view, Generated/SpriteData
│   ├── DesignSystem/           Colors (light/dark), spacing, radii, typography
│   └── Storage/                App Group snapshot store
├── PocketBooWidget/            WidgetKit extension (small + medium)
├── PocketBooTests/             XCTest: status engine, freshness, sprites, backend decoding
├── supabase/
│   ├── migrations/             Schema, RLS policies, RPCs
│   ├── functions/              Edge Functions: OAuth start/callback, sync, disconnect
│   └── tests/                  RLS test suite (3 accounts) + Edge logic tests
├── tools/
│   ├── sprites/build_sprites.py   Generates ALL creature art (single source of truth)
│   └── db/run_rls_tests.sh        Runs the RLS suite on a throwaway Postgres
├── Art/                        Exported PNGs (Characters/<Species>/<id>_<pose>.png, Flowers/) + sheets
├── docs/BRAND.md               Visual identity: peonies & lilies, palette, rules
└── docs/WEARABLES.md           WHOOP/Oura setup, scopes, limitations, scheduling
```

## Quick start (demo mode — no accounts, no wearables)

Requirements: **Xcode 16 or newer** (the project uses synchronized folders), iOS 17+ device or simulator.

1. Open `PocketBoo.xcodeproj`.
2. Edit `Config/Base.xcconfig`:
   - `POCKETBOO_BUNDLE_PREFIX` → a reverse-DNS prefix you own (e.g. `com.yourname`)
   - `DEVELOPMENT_TEAM` → your Team ID (or leave empty and pick a team in *Signing & Capabilities* for both targets)
3. Select the **PocketBoo** scheme and run on your iPhone (or a simulator).
4. In onboarding choose **Explore in demo mode**, pair with the simulated partner **Sunny**, and finish.
5. Add the widget: long-press the home screen → **Edit** → **PocketBoo** → small or medium.
6. On the Home tab use the **Demo · status simulator** to flip Sunny between sleeping / awake / active / resting / frazzled / unknown, simulate stale data, or pause their sharing. The widget follows within a moment (iOS permitting).

With "Automatically manage signing", Xcode registers the App Group (`group.<prefix>.pocketboo`) for both targets. If the widget shows the placeholder forever, check both targets list the same App Group under *Signing & Capabilities*.

Run tests with **⌘U** (or `xcodebuild test -scheme PocketBoo -destination 'platform=iOS Simulator,name=iPhone 16'`).

## Live mode (two real accounts)

### 1. Supabase project

```bash
brew install supabase/tap/supabase
supabase login
supabase link --project-ref <your-project-ref>
supabase db push                      # applies supabase/migrations
```

In the Supabase dashboard → *Authentication → Providers → Email*: for weekend testing, turn **off** "Confirm email" so sign-up returns a session immediately (otherwise users confirm by email, then sign in).

### 2. App configuration

```bash
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # git-ignored
```

Fill in `SUPABASE_HOST` (bare host, e.g. `abcd1234.supabase.co` — no `https://`, xcconfig treats `//` as a comment) and `SUPABASE_ANON_KEY` (the anon/publishable key — **never** the service-role key). Rebuild.

### 3. Pair two phones

1. Phone A: onboarding → create account → **Invite** → share the 6-character code.
2. Phone B: onboarding → create account → **I have a code** → enter it → **Accept & pair**.
3. Each person turns on sharing (onboarding step, or *Settings → Privacy*).
4. No wearable yet? *Settings → Account → Set my status (simulated)*. Your partner sees it labelled **Simulated**.

### 4. Wearables (optional, needs developer credentials)

See [docs/WEARABLES.md](docs/WEARABLES.md). Short version:

```bash
cp supabase/.env.example supabase/.env      # fill in keys (git-ignored)
supabase secrets set --env-file supabase/.env
supabase functions deploy wearable-oauth-start wearable-oauth-callback wearable-sync wearable-disconnect
```

Register `https://<project-ref>.supabase.co/functions/v1/wearable-oauth-callback` as the redirect URI in the WHOOP and Oura developer consoles, then schedule `wearable-sync` (SQL in docs/WEARABLES.md).

## Environment variables

| Where | Name | Purpose |
|---|---|---|
| `Config/Base.xcconfig` | `POCKETBOO_BUNDLE_PREFIX` | Bundle ID prefix for app/widget/tests |
| `Config/Base.xcconfig` | `DEVELOPMENT_TEAM` | Apple Team ID (optional) |
| `Config/Base.xcconfig` | `POCKETBOO_APP_GROUP` | App Group shared by app + widget (derived from prefix) |
| `Config/Secrets.xcconfig` | `SUPABASE_HOST` | `<ref>.supabase.co` — enables live mode |
| `Config/Secrets.xcconfig` | `SUPABASE_ANON_KEY` | Anon/publishable key (safe for clients; RLS protects data) |
| Supabase secrets | `TOKEN_ENCRYPTION_KEY` | base64 32-byte AES-GCM key for OAuth tokens at rest |
| Supabase secrets | `CRON_SECRET` | Shared secret for the scheduled `wearable-sync` call |
| Supabase secrets | `WHOOP_CLIENT_ID` / `WHOOP_CLIENT_SECRET` | WHOOP developer app |
| Supabase secrets | `OURA_CLIENT_ID` / `OURA_CLIENT_SECRET` | Oura OAuth app |
| Supabase secrets (optional) | `OAUTH_REDIRECT_URI`, `APP_CALLBACK_URL` | Override defaults |

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected into Edge Functions automatically. Nothing secret is committed; `.gitignore` covers `Config/Secrets.xcconfig` and `supabase/.env`.

## Architecture in one screen

```
 Partner's WHOOP / Oura ──OAuth──► Edge Functions (tokens encrypted, server-only)
                                        │ fetch → normalize → StatusEngine
                                        ▼
                               partner_statuses (Postgres, RLS)
                                        │ get_dashboard() — RLS decides what you may see
                                        ▼
   iOS app: LiveDataSource ─► AppModel ─► Home / Together / Settings
                                   │
                                   └─► WidgetBridge ─► App Group snapshot ─► WidgetKit
```

- **Status is provider-independent.** Adapters turn WHOOP/Oura payloads into `Observations`; one engine (`status-engine.ts`, mirrored by `StatusResolver.swift`) picks a status by priority: sleeping › exercising › awake › recovering › stressed › unknown. No evidence → `unknown`, never "awake".
- **Freshness is honest.** ≤15 min fresh, ≤60 min aging, >60 min shown in the past tense ("Your Boo was sleeping"), >12 h → "off the radar". The widget pre-computes entries at those thresholds so labels age even if iOS doesn't let the app refresh.
- **The widget only reads a sanitized snapshot** (name, creature, status, timestamps) from the App Group. No tokens, no raw metrics, no network.
- **Demo and live never mix.** `DemoDataSource` and `LiveDataSource` are separate implementations of one protocol; demo data is tagged `simulated` and labelled in every surface, including the widget.
- **Creature art is data.** `tools/sprites/build_sprites.py` composes each species body + face + pose props into 32×32 palette-indexed frames, writes `Shared/Characters/Generated/SpriteData.swift`, exports PNGs, and builds the app icon. The app renders frames with nearest-neighbour scaling and swaps palettes for color variants, so silhouettes stay pixel-identical across poses and colors.

## Tests

| Suite | Command | Covers |
|---|---|---|
| RLS / authorization | `./tools/db/run_rls_tests.sh` | 46 checks with accounts A, B (paired) and C (stranger): profiles, invites, sharing categories, pause, credentials, interactions, unlink, anon |
| Edge logic | `node --experimental-strip-types --test supabase/tests/edge.test.ts` | Status engine priorities, WHOOP/Oura mappers, token encryption |
| iOS | ⌘U in Xcode | Status resolver, freshness/presentation, sprite data integrity, backend date/JSON decoding |

## Regenerating art

```bash
python3 tools/sprites/build_sprites.py      # needs Pillow
```

Edit species shapes, faces, poses or palettes in that one file; never hand-edit `SpriteData.swift`.

## Moving this into its own repository

This project was scaffolded inside another repository's branch. To give it its own repo with history:

```bash
git subtree split --prefix=PocketBoo -b pocketboo-only
mkdir ../pocketboo && cd ../pocketboo && git init
git pull ../<this-repo> pocketboo-only
git remote add origin git@github.com:<you>/pocketboo.git && git push -u origin main
```
