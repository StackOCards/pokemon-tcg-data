import Foundation

enum WearableProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case whoop
    case oura

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whoop: return "WHOOP"
        case .oura: return "Oura"
        }
    }
}

/// Where a status came from. `simulated` is always labelled in the UI.
enum StatusSource: String, Codable, Sendable {
    case whoop
    case oura
    case simulated

    var provider: WearableProvider? { WearableProvider(rawValue: rawValue) }

    var displayName: String {
        switch self {
        case .whoop: return "WHOOP"
        case .oura: return "Oura"
        case .simulated: return "Simulated"
        }
    }
}

/// Presentation thresholds — not promises about provider update frequency.
enum StatusFreshness: String, Codable, Sendable {
    /// updated within 15 minutes
    case fresh
    /// 15–60 minutes
    case aging
    /// older than 60 minutes: shown in the past tense
    case stale
    /// no usable data, or older than 12 hours
    case unavailable

    static let freshLimit: TimeInterval = 15 * 60
    static let agingLimit: TimeInterval = 60 * 60
    static let unavailableLimit: TimeInterval = 12 * 60 * 60

    static func of(updatedAt: Date?, now: Date) -> StatusFreshness {
        guard let updatedAt else { return .unavailable }
        let age = max(0, now.timeIntervalSince(updatedAt))
        if age <= freshLimit { return .fresh }
        if age <= agingLimit { return .aging }
        if age <= unavailableLimit { return .stale }
        return .unavailable
    }

    /// Instants at which this snapshot will change freshness bucket — used
    /// by the widget timeline so the label ages honestly without new data.
    static func transitionDates(updatedAt: Date?, after now: Date) -> [Date] {
        guard let updatedAt else { return [] }
        return [freshLimit, agingLimit, unavailableLimit]
            .map { updatedAt.addingTimeInterval($0 + 1) }
            .filter { $0 > now }
    }
}

/// Provider-independent status for one person, as returned by the backend.
struct PartnerStatusSnapshot: Codable, Equatable, Sendable {
    var userId: UUID?
    var status: PartnerStatus
    var confidence: Double?
    var source: StatusSource?
    /// When the underlying wearable evidence happened.
    var observedAt: Date?
    /// When the backend last successfully confirmed this status.
    var updatedAt: Date

    var isSimulated: Bool { source == .simulated }

    func freshness(at now: Date = Date()) -> StatusFreshness {
        if status == .unknown && observedAt == nil { return .unavailable }
        return StatusFreshness.of(updatedAt: updatedAt, now: now)
    }

    func isStale(at now: Date = Date()) -> Bool {
        let f = freshness(at: now)
        return f == .stale || f == .unavailable
    }
}
