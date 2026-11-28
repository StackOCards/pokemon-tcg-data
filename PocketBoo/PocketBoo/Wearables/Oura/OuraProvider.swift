import Foundation

/// Oura integration — client side.
///
/// As with WHOOP, everything that touches Oura tokens runs server-side:
///   supabase/functions/_shared/providers/oura.ts    (client + mapper)
///   supabase/functions/wearable-oauth-*             (OAuth)
///   supabase/functions/wearable-sync                (fetch → resolve → persist)
///
/// Oura's heart-rate samples carry a `source` (sleep/awake/rest/workout/live)
/// which gives the best available near-real-time sleep signal, but data only
/// arrives after the ring syncs with the Oura app. See docs/WEARABLES.md.
enum OuraProvider {
    static let provider = WearableProvider.oura
    static let scopes = ["daily", "heartrate", "workout", "session"]
}
