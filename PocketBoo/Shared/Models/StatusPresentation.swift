import Foundation

/// Everything a surface (Home, Together, Widget) needs to describe a
/// partner's state. Shared so the app and the widget always say the same
/// thing about the same data.
struct StatusPresentation: Equatable {
    enum Availability: Equatable {
        case live           // fresh or aging data
        case stale          // shown in the past tense
        case unavailable    // too old / no data: creature looks around
        case paused         // partner paused sharing
        case noPartner
    }

    var pose: CreaturePose
    var status: PartnerStatus
    var headline: String
    var message: String
    var availability: Availability
    var freshness: StatusFreshness
    var updatedAt: Date?
    var isSimulated: Bool
    var sourceName: String?

    init(snapshot: PartnerStatusSnapshot?, sharingPaused: Bool = false, hasPartner: Bool = true, now: Date = Date()) {
        guard hasPartner else {
            self.init(pose: .idle, status: .unknown, headline: "No Boo yet", message: "Invite your person to pair up.",
                      availability: .noPartner, freshness: .unavailable, updatedAt: nil, isSimulated: false, sourceName: nil)
            return
        }
        if sharingPaused {
            self.init(pose: .idle, status: .unknown, headline: "Sharing is paused", message: "Your Boo is taking a little privacy break.",
                      availability: .paused, freshness: .unavailable, updatedAt: snapshot?.updatedAt, isSimulated: false, sourceName: nil)
            return
        }
        guard let snapshot else {
            self.init(pose: .unknown, status: .unknown, headline: PartnerStatus.unknown.headline(), message: "Checking in soon.",
                      availability: .unavailable, freshness: .unavailable, updatedAt: nil, isSimulated: false, sourceName: nil)
            return
        }

        let freshness = snapshot.freshness(at: now)
        let status = snapshot.status
        switch freshness {
        case .fresh, .aging:
            self.init(pose: status.pose, status: status, headline: status.headline(),
                      message: status.message(seed: snapshot.observedAt ?? snapshot.updatedAt),
                      availability: status == .unknown ? .unavailable : .live,
                      freshness: freshness, updatedAt: snapshot.updatedAt,
                      isSimulated: snapshot.isSimulated, sourceName: snapshot.source?.displayName)
        case .stale:
            self.init(pose: status == .unknown ? .unknown : status.pose, status: status,
                      headline: status.staleHeadline(), message: "Last update may be out of date.",
                      availability: .stale, freshness: freshness, updatedAt: snapshot.updatedAt,
                      isSimulated: snapshot.isSimulated, sourceName: snapshot.source?.displayName)
        case .unavailable:
            self.init(pose: .unknown, status: .unknown, headline: PartnerStatus.unknown.staleHeadline(),
                      message: "Waiting for an update.", availability: .unavailable, freshness: freshness,
                      updatedAt: snapshot.updatedAt, isSimulated: snapshot.isSimulated, sourceName: snapshot.source?.displayName)
        }
    }

    init(pose: CreaturePose, status: PartnerStatus, headline: String, message: String, availability: Availability,
         freshness: StatusFreshness, updatedAt: Date?, isSimulated: Bool, sourceName: String?) {
        self.pose = pose
        self.status = status
        self.headline = headline
        self.message = message
        self.availability = availability
        self.freshness = freshness
        self.updatedAt = updatedAt
        self.isSimulated = isSimulated
        self.sourceName = sourceName
    }

    /// Short line for the small widget.
    var shortHeadline: String {
        switch availability {
        case .live: return status.shortHeadline
        case .stale: return status == .unknown ? "Off the radar" : "Was \(status.label.lowercased())"
        case .unavailable: return "Off the radar"
        case .paused: return "Sharing paused"
        case .noPartner: return "No Boo yet"
        }
    }

    /// The scene palette to use. Stale data gets the neutral palette so it
    /// never looks "live".
    var themePose: CreaturePose {
        switch availability {
        case .live: return pose
        case .stale, .unavailable: return .unknown
        case .paused, .noPartner: return .idle
        }
    }
}
