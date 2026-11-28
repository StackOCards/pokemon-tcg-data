import Foundation

enum DataMode: String, Codable, Sendable {
    /// Local simulated partner, no account or wearable needed. Always labelled.
    case demo
    /// Real Supabase account, real pairing, real (or explicitly simulated) status.
    case live
}

/// The user's own profile as stored locally and in `profiles`.
struct LocalProfile: Codable, Equatable, Sendable {
    var displayName: String
    var creature: CreatureIdentity
}

struct SharingPreferences: Codable, Equatable, Sendable {
    var sharingEnabled: Bool = false
    var shareSleep: Bool = true
    var shareActivity: Bool = true
    var shareRecovery: Bool = false
    var shareStress: Bool = false
}

struct NotificationPreferences: Codable, Equatable, Sendable {
    var partnerWakes: Bool = true
    var partnerExercises: Bool = false
    var hugs: Bool = true
}

struct WearableConnection: Codable, Equatable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case connected, error, disconnected }

    var provider: WearableProvider
    var state: State
    var lastSyncedAt: Date?
    var lastError: String?

    var id: WearableProvider { provider }
    var isConnected: Bool { state == .connected || state == .error }
}

enum InteractionType: String, Codable, Sendable {
    case hug, heart
}

struct PartnerInteraction: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var type: InteractionType
    var fromPartner: Bool
    var createdAt: Date
    var readAt: Date?
}

struct PartnerInfo: Codable, Equatable, Sendable {
    var userId: UUID?
    var displayName: String
    var creature: CreatureIdentity
    var status: PartnerStatusSnapshot?
    var sharingEnabled: Bool
}

enum PairingState: Equatable, Sendable {
    case unpaired
    /// I created an invite and I'm waiting for my person to accept.
    case invitePending(code: String)
    case paired(PartnerInfo)

    var partner: PartnerInfo? {
        if case .paired(let p) = self { return p }
        return nil
    }
}

/// Everything the backend knows about "me + my person", fetched in one go.
struct RemoteState: Equatable, Sendable {
    var pairing: PairingState
    var myStatus: PartnerStatusSnapshot?
    var sharing: SharingPreferences
    var wearables: [WearableConnection]
    var unreadInteractions: [PartnerInteraction]
}

struct UserFacingError: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String

    init(_ title: String, _ message: String) {
        self.title = title
        self.message = message
    }

    init(_ error: Error, title: String = "Something went wrong") {
        self.title = title
        self.message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
