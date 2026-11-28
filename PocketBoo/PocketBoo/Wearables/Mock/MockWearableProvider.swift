import Foundation

/// Demo-mode provider: fabricates observations that resolve to a chosen
/// status. Lives behind the same protocol as real providers, so the full
/// pipeline (observations → resolver → snapshot → widget) is exercised.
/// Its output is always tagged `.simulated` and labelled in the UI.
struct MockWearableProvider: WearableProviderClient {
    var target: PartnerStatus
    var now: Date = Date()

    var provider: WearableProvider? { nil }

    func fetchLatestObservations(for userId: UUID) async throws -> WearableObservations {
        Self.observations(for: target, now: now)
    }

    static func observations(for status: PartnerStatus, now: Date) -> WearableObservations {
        var obs = WearableObservations(provider: nil, fetchedAt: now)
        switch status {
        case .sleeping:
            obs.sleeps = [.init(start: now.addingTimeInterval(-2.5 * 3600), end: nil)]
        case .awake:
            obs.sleeps = [.init(start: now.addingTimeInterval(-9 * 3600), end: now.addingTimeInterval(-40 * 60))]
        case .exercising:
            obs.workouts = [.init(start: now.addingTimeInterval(-18 * 60), end: nil)]
        case .recovering:
            obs.recovery = .init(score: 28, lowThreshold: 34, measuredAt: now.addingTimeInterval(-3 * 3600))
        case .stressed:
            obs.stress = .init(level: .high, measuredAt: now.addingTimeInterval(-25 * 60))
        case .unknown:
            break
        }
        return obs
    }
}
