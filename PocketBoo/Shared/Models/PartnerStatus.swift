import Foundation

/// Normalized, provider-independent status. Wearable data only ever changes
/// which of these a creature is showing — never the creature itself.
enum PartnerStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case sleeping
    case awake
    case exercising
    case stressed
    case recovering
    case unknown

    var id: String { rawValue }

    /// Lower wins. A weak stress inference can never override confirmed
    /// sleep or a workout session.
    var priority: Int {
        switch self {
        case .sleeping: return 0
        case .exercising: return 1
        case .awake: return 2
        case .recovering: return 3
        case .stressed: return 4
        case .unknown: return 5
        }
    }

    var pose: CreaturePose {
        switch self {
        case .sleeping: return .sleeping
        case .awake: return .awake
        case .exercising: return .exercising
        case .stressed: return .stressed
        case .recovering: return .recovering
        case .unknown: return .unknown
        }
    }

    /// Short label used in badges and the developer switcher.
    var label: String {
        switch self {
        case .sleeping: return "Sleeping"
        case .awake: return "Awake"
        case .exercising: return "Active"
        case .stressed: return "Frazzled"
        case .recovering: return "Resting"
        case .unknown: return "Unknown"
        }
    }

    var symbolName: String {
        switch self {
        case .sleeping: return "moon.zzz.fill"
        case .awake: return "sun.max.fill"
        case .exercising: return "figure.run"
        case .stressed: return "cloud.drizzle.fill"
        case .recovering: return "cup.and.saucer.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    /// "Your Boo is sleeping." — present tense, only used for fresh/aging data.
    func headline(name: String? = nil) -> String {
        let who = name ?? "Your Boo"
        switch self {
        case .sleeping: return "\(who) is sleeping"
        case .awake: return "\(who) is awake!"
        case .exercising: return "\(who) is getting active!"
        case .stressed: return "\(who) might need a hug"
        case .recovering: return "\(who) is taking it easy"
        case .unknown: return "Waiting for an update"
        }
    }

    /// Compact headline for the small widget, where every character counts.
    var shortHeadline: String {
        switch self {
        case .sleeping: return "Sleeping"
        case .awake: return "Awake!"
        case .exercising: return "Zoomies!"
        case .stressed: return "Needs a hug?"
        case .recovering: return "Taking it easy"
        case .unknown: return "Off the radar"
        }
    }

    /// Past tense headline for stale data — never present stale data as current.
    func staleHeadline(name: String? = nil) -> String {
        let who = name ?? "Your Boo"
        switch self {
        case .sleeping: return "\(who) was sleeping"
        case .awake: return "\(who) was up and about"
        case .exercising: return "\(who) was getting active"
        case .stressed: return "\(who) seemed a little frazzled"
        case .recovering: return "\(who) was taking it easy"
        case .unknown: return "\(who) is off the radar"
        }
    }

    var messages: [String] {
        switch self {
        case .sleeping: return ["Tucked in for the night.", "Having sweet dreams.", "Snug as a bug."]
        case .awake: return ["Good morning, sleepyhead.", "Ready for the day.", "Up and about."]
        case .exercising: return ["Zoomies!", "On the move.", "Working up a sweat."]
        case .stressed: return ["A little overwhelmed?", "Sending good vibes.", "Maybe send a hug?"]
        case .recovering: return ["A little recharge.", "Rest and reset.", "Cozy mode on."]
        case .unknown: return ["Checking in soon.", "Your Boo is off the radar.", "No news just yet."]
        }
    }

    /// Stable message choice so copy doesn't flicker between renders.
    func message(seed: Date?) -> String {
        let list = messages
        guard let seed else { return list[0] }
        let index = Int(seed.timeIntervalSince1970 / 600) % list.count
        return list[abs(index)]
    }

    /// Only some transitions are worth a notification. Never stress.
    var notificationCopy: String? {
        switch self {
        case .awake: return "Your Boo is awake! ☀️"
        case .exercising: return "Your Boo is getting their zoomies in 🏃"
        default: return nil
        }
    }
}

/// The visual pose a creature sprite is drawn in.
enum CreaturePose: String, Codable, CaseIterable, Sendable {
    case idle, awake, sleeping, exercising, recovering, stressed, unknown
}
