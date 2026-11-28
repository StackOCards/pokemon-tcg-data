import Foundation

/// Normalized evidence from any wearable. Provider adapters translate raw
/// WHOOP/Oura payloads into this shape; the status engine only sees this.
///
/// In production the real adapters run server-side (supabase/functions/_shared/providers)
/// because OAuth tokens must never live on the device. On iOS this model
/// powers the mock provider, previews and the unit tests, and keeps the app's
/// status logic byte-for-byte comparable with the backend's.
struct WearableObservations: Equatable, Sendable {
    struct Session: Equatable, Sendable {
        var start: Date
        /// nil while the session is still in progress
        var end: Date?
    }

    enum HeartRateContext: String, Sendable {
        case sleep, awake, rest, workout, live, other
    }

    struct HeartRateSample: Equatable, Sendable {
        var timestamp: Date
        var context: HeartRateContext
    }

    struct Recovery: Equatable, Sendable {
        /// 0–100, provider-normalized (WHOOP recovery %, Oura readiness score)
        var score: Double
        /// below this the provider itself considers recovery low
        var lowThreshold: Double
        var measuredAt: Date
    }

    enum StressLevel: String, Sendable { case low, normal, high }

    struct Stress: Equatable, Sendable {
        var level: StressLevel
        var measuredAt: Date
    }

    var provider: WearableProvider?
    var fetchedAt: Date
    var sleeps: [Session] = []
    var workouts: [Session] = []
    var latestHeartRate: HeartRateSample?
    var recovery: Recovery?
    var stress: Stress?
}

/// Anything that can produce observations for a user.
protocol WearableProviderClient: Sendable {
    var provider: WearableProvider? { get }
    func fetchLatestObservations(for userId: UUID) async throws -> WearableObservations
}

enum WearableError: LocalizedError {
    case notConnected
    case authorizationExpired
    case rateLimited(retryAfter: TimeInterval?)
    case providerUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "No wearable is connected."
        case .authorizationExpired: return "Your wearable connection expired. Please reconnect."
        case .rateLimited: return "The wearable service is busy. We'll try again shortly."
        case .providerUnavailable(let message): return message
        }
    }
}

/// What a provider offers and how PocketBoo uses it — shown on the connect screen.
struct WearableProviderInfo: Identifiable {
    let provider: WearableProvider
    let tagline: String
    let signals: [String]
    let limitations: String

    var id: WearableProvider { provider }

    static let all: [WearableProviderInfo] = [
        WearableProviderInfo(
            provider: .whoop,
            tagline: "Sleep, workouts and recovery",
            signals: ["Wake-ups (after sleep is processed)", "Workouts", "Recovery"],
            limitations: "WHOOP shares sleep after you wake up, so bedtime may show as “off the radar”."),
        WearableProviderInfo(
            provider: .oura,
            tagline: "Sleep, readiness, activity and stress",
            signals: ["Sleep & wake-ups", "Workouts", "Readiness", "Daytime stress (optional)"],
            limitations: "Oura updates when your ring syncs with its app, so changes can lag."),
    ]
}
