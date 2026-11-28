import Foundation

/// Fully local demo: a simulated partner whose status you control from the
/// developer switcher. Everything it produces is tagged `.simulated`.
@MainActor
final class DemoDataSource: PocketBooDataSource {
    let mode: DataMode = .demo

    private struct Stored: Codable {
        var paired = false
        var partnerStatus: PartnerStatus = .sleeping
        var partnerStatusSetAt = Date()
        var simulateStale = false
        var partnerSharing = true
        var mySharing = SharingPreferences(sharingEnabled: true)
        var myStatus: PartnerStatus = .awake
        var wearables: [WearableProvider] = []
        var interactions: [PartnerInteraction] = []
        var hugBackAt: Date?
    }

    static let demoPartner = CreatureIdentity(species: .pip, color: .butter, name: "Pip")
    static let demoPartnerName = "Sunny"

    private let defaults: UserDefaults
    private let key = "pocketboo.demo.state.v1"
    private var stored: Stored {
        didSet { persist() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = s
        } else {
            stored = Stored()
        }
    }

    // MARK: Demo-only controls (developer status switcher)

    var partnerStatus: PartnerStatus { stored.partnerStatus }
    var simulateStale: Bool { stored.simulateStale }

    func setPartnerStatus(_ status: PartnerStatus) {
        stored.partnerStatus = status
        stored.partnerStatusSetAt = Date()
        stored.simulateStale = false
    }

    func setSimulateStale(_ stale: Bool) {
        stored.simulateStale = stale
    }

    func setPartnerSharing(_ enabled: Bool) {
        stored.partnerSharing = enabled
    }

    func reset() {
        defaults.removeObject(forKey: key)
        stored = Stored()
    }

    // MARK: PocketBooDataSource

    func loadState() async throws -> RemoteState {
        try await Task.sleep(nanoseconds: 250_000_000) // feel like a network call
        let now = Date()

        if let hugBack = stored.hugBackAt, now >= hugBack {
            stored.interactions.append(PartnerInteraction(id: UUID(), type: .hug, fromPartner: true, createdAt: hugBack, readAt: nil))
            stored.hugBackAt = nil
        }

        let pairing: PairingState
        if stored.paired {
            pairing = .paired(PartnerInfo(userId: nil, displayName: Self.demoPartnerName, creature: Self.demoPartner,
                                          status: stored.partnerSharing ? partnerSnapshot(now: now) : nil,
                                          sharingEnabled: stored.partnerSharing))
        } else {
            pairing = .unpaired
        }

        return RemoteState(
            pairing: pairing,
            myStatus: snapshot(for: stored.myStatus, at: now, updatedAt: now),
            sharing: stored.mySharing,
            wearables: stored.wearables.map { WearableConnection(provider: $0, state: .connected, lastSyncedAt: now, lastError: nil) },
            unreadInteractions: stored.interactions.filter { $0.fromPartner && $0.readAt == nil })
    }

    /// Runs the real pipeline: mock observations → StatusResolver → snapshot.
    private func partnerSnapshot(now: Date) -> PartnerStatusSnapshot {
        let updatedAt = stored.simulateStale ? now.addingTimeInterval(-2.5 * 3600) : now
        let evaluationTime = stored.simulateStale ? updatedAt : now
        return snapshot(for: stored.partnerStatus, at: evaluationTime, updatedAt: updatedAt)
    }

    private func snapshot(for status: PartnerStatus, at now: Date, updatedAt: Date) -> PartnerStatusSnapshot {
        let obs = MockWearableProvider.observations(for: status, now: now)
        let resolution = StatusResolver(now: now).resolve(obs)
        return PartnerStatusSnapshot(userId: nil, status: resolution.status, confidence: resolution.confidence,
                                     source: .simulated, observedAt: resolution.observedAt, updatedAt: updatedAt)
    }

    func saveProfile(_ profile: LocalProfile) async throws {}

    func createInvite() async throws -> String { "DEMO42" }

    func acceptInvite(code: String) async throws {
        stored.paired = true
    }

    /// Demo convenience: pair instantly with the simulated partner.
    func pairWithDemoPartner() {
        stored.paired = true
    }

    func unlinkPartner() async throws {
        stored.paired = false
    }

    func updateSharing(_ prefs: SharingPreferences) async throws {
        stored.mySharing = prefs
    }

    func send(_ interaction: InteractionType) async throws {
        stored.interactions.append(PartnerInteraction(id: UUID(), type: interaction, fromPartner: false, createdAt: Date(), readAt: nil))
        // The demo partner is very affectionate.
        stored.hugBackAt = Date().addingTimeInterval(4)
    }

    func markInteractionsRead() async throws {
        let now = Date()
        stored.interactions = stored.interactions.map { var i = $0; if i.fromPartner && i.readAt == nil { i.readAt = now }; return i }
    }

    func setSimulatedStatus(_ status: PartnerStatus) async throws {
        stored.myStatus = status
    }

    func beginWearableConnection(_ provider: WearableProvider) async throws -> URL? {
        if !stored.wearables.contains(provider) { stored.wearables.append(provider) }
        return nil
    }

    func disconnectWearable(_ provider: WearableProvider) async throws {
        stored.wearables.removeAll { $0 == provider }
    }

    func requestSync() async throws {}

    private func persist() {
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: key) }
    }
}
