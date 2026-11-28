import Foundation

/// WHOOP integration — client side.
///
/// The WHOOP OAuth flow, token storage/refresh, API calls and mapping to
/// `WearableObservations` all run server-side:
///   supabase/functions/_shared/providers/whoop.ts   (client + mapper)
///   supabase/functions/wearable-oauth-start          (authorize URL + state)
///   supabase/functions/wearable-oauth-callback       (code exchange, encrypted storage)
///   supabase/functions/wearable-sync                 (fetch → resolve → persist)
///
/// The app only starts the flow and shows connection state; it never holds
/// WHOOP tokens. See docs/WEARABLES.md for scopes and limitations.
enum WHOOPProvider {
    static let provider = WearableProvider.whoop
    static let scopes = ["offline", "read:sleep", "read:workout", "read:recovery", "read:cycles"]
}
