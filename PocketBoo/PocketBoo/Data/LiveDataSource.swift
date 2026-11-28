import Foundation

/// Production data path: Supabase auth + RLS-protected tables + RPCs.
/// Never substitutes fake data — failures surface as errors and the UI
/// keeps showing the last real snapshot with an honest timestamp.
@MainActor
final class LiveDataSource: PocketBooDataSource {
    let mode: DataMode = .live
    let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    // MARK: Auth (live only)

    var isSignedIn: Bool { client.isSignedIn }
    var email: String? { client.session?.email }

    func signUp(email: String, password: String) async throws {
        try await client.signUp(email: email, password: password)
    }

    func signIn(email: String, password: String) async throws {
        try await client.signIn(email: email, password: password)
    }

    func signOut() async {
        await client.signOut()
    }

    // MARK: PocketBooDataSource

    func loadState() async throws -> RemoteState {
        let dto: DashboardDTO = try await client.rpc("get_dashboard")
        return dto.toRemoteState()
    }

    func saveProfile(_ profile: LocalProfile) async throws {
        guard let id = client.userId else { throw BackendError.notSignedIn }
        try await client.upsert("profiles", ProfileRow(
            id: id, displayName: profile.displayName, characterId: profile.creature.species.rawValue,
            characterName: profile.creature.name, characterColor: profile.creature.color.rawValue), onConflict: "id")
    }

    func createInvite() async throws -> String {
        try await client.rpc("create_invite")
    }

    func acceptInvite(code: String) async throws {
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        let _: UUID = try await client.rpc("accept_invite", params: ["invite_code": cleaned])
    }

    func unlinkPartner() async throws {
        try await client.rpcVoid("unlink_partner")
    }

    func updateSharing(_ prefs: SharingPreferences) async throws {
        guard let id = client.userId else { throw BackendError.notSignedIn }
        try await client.upsert("sharing_preferences", SharingRow(
            userId: id, sharingEnabled: prefs.sharingEnabled, shareSleep: prefs.shareSleep,
            shareActivity: prefs.shareActivity, shareRecovery: prefs.shareRecovery, shareStress: prefs.shareStress),
            onConflict: "user_id")
    }

    func send(_ interaction: InteractionType) async throws {
        let _: UUID = try await client.rpc("send_interaction", params: ["kind": interaction.rawValue])
    }

    func markInteractionsRead() async throws {
        try await client.rpcVoid("mark_interactions_read")
    }

    func setSimulatedStatus(_ status: PartnerStatus) async throws {
        try await client.rpcVoid("set_simulated_status", params: ["new_status": status.rawValue])
    }

    func beginWearableConnection(_ provider: WearableProvider) async throws -> URL? {
        struct Response: Decodable { let authorizeUrl: URL }
        let r: Response = try await client.invoke("wearable-oauth-start", body: ["provider": provider.rawValue])
        return r.authorizeUrl
    }

    func disconnectWearable(_ provider: WearableProvider) async throws {
        struct Response: Decodable { let ok: Bool }
        let _: Response = try await client.invoke("wearable-disconnect", body: ["provider": provider.rawValue])
    }

    func requestSync() async throws {
        struct Response: Decodable { let ok: Bool }
        let _: Response = try await client.invoke("wearable-sync", body: SupabaseClient.EmptyBody())
    }
}

// MARK: - Wire formats (snake_case on the wire)

private struct ProfileRow: Encodable {
    let id: UUID
    let displayName: String
    let characterId: String
    let characterName: String
    let characterColor: String
}

private struct SharingRow: Encodable {
    let userId: UUID
    let sharingEnabled: Bool
    let shareSleep: Bool
    let shareActivity: Bool
    let shareRecovery: Bool
    let shareStress: Bool
}

/// Shape returned by the `get_dashboard()` RPC (see supabase/migrations).
struct DashboardDTO: Decodable {
    struct Profile: Decodable {
        let id: UUID
        let displayName: String?
        let characterId: String
        let characterName: String?
        let characterColor: String?

        var creature: CreatureIdentity {
            CreatureIdentity(species: CreatureSpecies(rawValue: characterId) ?? .bun,
                             color: characterColor.flatMap(CreatureColor.init(rawValue:)),
                             name: characterName)
        }
    }

    struct Status: Decodable {
        let userId: UUID?
        let status: String
        let confidence: Double?
        let source: String?
        let observedAt: Date?
        let updatedAt: Date

        var snapshot: PartnerStatusSnapshot {
            PartnerStatusSnapshot(userId: userId, status: PartnerStatus(rawValue: status) ?? .unknown,
                                  confidence: confidence, source: source.flatMap(StatusSource.init(rawValue:)),
                                  observedAt: observedAt, updatedAt: updatedAt)
        }
    }

    struct Sharing: Decodable {
        let sharingEnabled: Bool
        let shareSleep: Bool
        let shareActivity: Bool
        let shareRecovery: Bool
        let shareStress: Bool
    }

    struct Wearable: Decodable {
        let provider: String
        let status: String
        let lastSyncedAt: Date?
        let lastError: String?
    }

    struct Relationship: Decodable {
        let id: UUID
        let status: String
        let inviteCode: String?
        let isInviter: Bool
    }

    struct Partner: Decodable {
        let id: UUID
        let displayName: String?
        let characterId: String
        let characterName: String?
        let characterColor: String?
        let sharingEnabled: Bool
        let status: Status?
    }

    struct Interaction: Decodable {
        let id: UUID
        let interactionType: String
        let createdAt: Date
    }

    let me: Profile?
    let sharing: Sharing?
    let myStatus: Status?
    let wearables: [Wearable]?
    let relationship: Relationship?
    let partner: Partner?
    let unreadInteractions: [Interaction]?

    func toRemoteState() -> RemoteState {
        let pairing: PairingState
        if let partner, relationship?.status == "active" {
            let creature = CreatureIdentity(species: CreatureSpecies(rawValue: partner.characterId) ?? .bun,
                                            color: partner.characterColor.flatMap(CreatureColor.init(rawValue:)),
                                            name: partner.characterName)
            pairing = .paired(PartnerInfo(userId: partner.id, displayName: partner.displayName ?? creature.name,
                                          creature: creature, status: partner.status?.snapshot,
                                          sharingEnabled: partner.sharingEnabled))
        } else if let relationship, relationship.status == "pending", relationship.isInviter, let code = relationship.inviteCode {
            pairing = .invitePending(code: code)
        } else {
            pairing = .unpaired
        }

        let prefs = sharing.map {
            SharingPreferences(sharingEnabled: $0.sharingEnabled, shareSleep: $0.shareSleep, shareActivity: $0.shareActivity,
                               shareRecovery: $0.shareRecovery, shareStress: $0.shareStress)
        } ?? SharingPreferences()

        let connections: [WearableConnection] = (wearables ?? []).compactMap { w in
            guard let provider = WearableProvider(rawValue: w.provider) else { return nil }
            return WearableConnection(provider: provider, state: WearableConnection.State(rawValue: w.status) ?? .disconnected,
                                      lastSyncedAt: w.lastSyncedAt, lastError: w.lastError)
        }

        let unread = (unreadInteractions ?? []).compactMap { i -> PartnerInteraction? in
            guard let type = InteractionType(rawValue: i.interactionType) else { return nil }
            return PartnerInteraction(id: i.id, type: type, fromPartner: true, createdAt: i.createdAt, readAt: nil)
        }

        return RemoteState(pairing: pairing, myStatus: myStatus?.snapshot, sharing: prefs,
                           wearables: connections, unreadInteractions: unread)
    }
}
