import Foundation
import Observation
import SwiftUI

/// Single source of UI truth. Views read from it and call intents on it;
/// all business logic (refreshing, pairing, privacy, widget publishing)
/// lives here or below, never in views.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable { case onboarding, main }

    // MARK: State
    private(set) var phase: Phase
    private(set) var mode: DataMode
    private(set) var profile: LocalProfile
    private(set) var pairing: PairingState = .unpaired
    private(set) var myStatus: PartnerStatusSnapshot?
    private(set) var sharing = SharingPreferences()
    private(set) var wearables: [WearableConnection] = []
    var notificationPrefs: NotificationPreferences { didSet { persistLocal(); Task { await notifications.ensureAuthorizedIfNeeded(notificationPrefs) } } }
    private(set) var incomingHug: PartnerInteraction?
    private(set) var isRefreshing = false
    private(set) var lastRefreshAt: Date?
    private(set) var lastRefreshError: String?
    var error: UserFacingError?

    let liveAvailable: Bool

    // MARK: Dependencies
    private let demo: DemoDataSource
    private let live: LiveDataSource?
    private let notifications = NotificationService()
    private let defaults: UserDefaults
    private var dataSource: PocketBooDataSource {
        if mode == .live, let live { return live }
        return demo
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = Self.loadLocal(defaults)
        self.profile = stored.profile ?? LocalProfile(displayName: "", creature: .default)
        self.notificationPrefs = stored.notificationPrefs ?? NotificationPreferences()
        self.demo = DemoDataSource(defaults: defaults)
        if let config = SupabaseConfig.fromBundle() {
            self.live = LiveDataSource(client: SupabaseClient(config: config))
        } else {
            self.live = nil
        }
        self.liveAvailable = live != nil
        let mode = stored.mode ?? .demo
        self.mode = (mode == .live && live == nil) ? .demo : mode
        self.phase = stored.onboardingComplete ? .main : .onboarding
    }

    // MARK: Derived

    var partner: PartnerInfo? { pairing.partner }
    var isSignedIn: Bool { live?.isSignedIn ?? false }
    var accountEmail: String? { live?.email }
    var isDemo: Bool { mode == .demo }

    func partnerPresentation(now: Date = Date()) -> StatusPresentation {
        guard let partner else { return StatusPresentation(snapshot: nil, hasPartner: false, now: now) }
        return StatusPresentation(snapshot: partner.status, sharingPaused: !partner.sharingEnabled, now: now)
    }

    func myPresentation(now: Date = Date()) -> StatusPresentation {
        if !sharing.sharingEnabled {
            return StatusPresentation(snapshot: myStatus, sharingPaused: true, now: now)
        }
        return StatusPresentation(snapshot: myStatus, now: now)
    }

    func connection(for provider: WearableProvider) -> WearableConnection? {
        wearables.first { $0.provider == provider && $0.isConnected }
    }

    // MARK: Refresh

    func refresh() async {
        guard !isRefreshing else { return }
        if mode == .live && !isSignedIn { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let previous = partner?.status
            let state = try await dataSource.loadState()
            apply(state)
            lastRefreshAt = Date()
            lastRefreshError = nil
            await notifyTransitions(from: previous, to: partner?.status, interactions: state.unreadInteractions)
        } catch BackendError.notSignedIn {
            lastRefreshError = "Signed out"
        } catch is CancellationError {
            // view went away; ignore
        } catch {
            // Keep showing the last real data; its timestamp will age honestly.
            lastRefreshError = UserFacingError(error).message
        }
        publishWidgetSnapshot()
        BackgroundRefresh.schedule()
    }

    private func apply(_ state: RemoteState) {
        pairing = state.pairing
        myStatus = state.myStatus
        sharing = state.sharing
        wearables = state.wearables
        if let hug = state.unreadInteractions.filter({ $0.type == .hug }).max(by: { $0.createdAt < $1.createdAt }) {
            incomingHug = hug
        }
    }

    private func notifyTransitions(from old: PartnerStatusSnapshot?, to new: PartnerStatusSnapshot?, interactions: [PartnerInteraction]) async {
        if let new, new.freshness() == .fresh, new.status != old?.status, old != nil {
            switch new.status {
            case .awake where notificationPrefs.partnerWakes:
                await notifications.post(title: "PocketBoo", body: PartnerStatus.awake.notificationCopy ?? "", id: "status-awake")
            case .exercising where notificationPrefs.partnerExercises:
                await notifications.post(title: "PocketBoo", body: PartnerStatus.exercising.notificationCopy ?? "", id: "status-exercising")
            default:
                break // never notify on inferred stress or other changes
            }
        }
        if notificationPrefs.hugs, let hug = interactions.first(where: { $0.type == .hug }) {
            await notifications.post(title: "PocketBoo", body: "Your Boo sent you a hug ♡", id: "hug-\(hug.id)")
        }
    }

    /// Writes the sanitized snapshot for the widget and asks WidgetKit to reload.
    func publishWidgetSnapshot() {
        let snapshot = WidgetSnapshot(
            partner: partner.map {
                WidgetSnapshot.Partner(displayName: $0.displayName, creature: $0.creature, status: $0.status,
                                       sharingPaused: !$0.sharingEnabled)
            },
            me: profile.creature,
            isDemoMode: mode == .demo,
            writtenAt: Date())
        WidgetBridge.publish(snapshot)
    }

    // MARK: Onboarding & profile

    func updateCreature(_ creature: CreatureIdentity) {
        profile.creature = creature
        persistLocal()
        Task { await syncProfile() }
        publishWidgetSnapshot()
    }

    func updateDisplayName(_ name: String) {
        profile.displayName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        persistLocal()
        Task { await syncProfile() }
    }

    private func syncProfile() async {
        guard mode == .live, isSignedIn else { return }
        do { try await dataSource.saveProfile(profile) } catch { self.error = UserFacingError(error, title: "Couldn't save your profile") }
    }

    func startDemo() {
        mode = .demo
        persistLocal()
    }

    func pairWithDemoPartner() {
        demo.pairWithDemoPartner()
        Task { await refresh() }
    }

    func completeOnboarding() {
        persistLocal(onboardingComplete: true)
        phase = .main
        Task { await refresh() }
    }

    // MARK: Account (live)

    func signUp(email: String, password: String) async -> Bool {
        await authenticate { try await $0.signUp(email: email, password: password) }
    }

    func signIn(email: String, password: String) async -> Bool {
        await authenticate { try await $0.signIn(email: email, password: password) }
    }

    private func authenticate(_ action: (LiveDataSource) async throws -> Void) async -> Bool {
        guard let live else { error = UserFacingError(BackendError.notConfigured); return false }
        do {
            try await action(live)
            mode = .live
            persistLocal()
            try await live.saveProfile(profile)
            await refresh()
            return true
        } catch {
            self.error = UserFacingError(error, title: "Couldn't sign in")
            return false
        }
    }

    func signOut() async {
        await live?.signOut()
        mode = .demo
        pairing = .unpaired
        myStatus = nil
        wearables = []
        persistLocal()
        await refresh()
    }

    // MARK: Pairing

    func createInvite() async -> String? {
        do {
            let code = try await dataSource.createInvite()
            if case .unpaired = pairing { pairing = .invitePending(code: code) }
            return code
        } catch {
            self.error = UserFacingError(error, title: "Couldn't create an invite")
            return nil
        }
    }

    func acceptInvite(code: String) async -> Bool {
        do {
            try await dataSource.acceptInvite(code: code)
            await refresh()
            return true
        } catch {
            self.error = UserFacingError(error, title: "Couldn't pair")
            return false
        }
    }

    func unlinkPartner() async {
        await perform("Couldn't unlink") { try await $0.unlinkPartner() }
    }

    // MARK: Privacy

    func updateSharing(_ prefs: SharingPreferences) async {
        let previous = sharing
        sharing = prefs // optimistic
        do {
            try await dataSource.updateSharing(prefs)
        } catch {
            sharing = previous
            self.error = UserFacingError(error, title: "Couldn't update sharing")
        }
    }

    // MARK: Interactions

    func sendHug() async -> Bool {
        do {
            try await dataSource.send(.hug)
            if mode == .demo {
                // The demo partner hugs back after a moment.
                Task { try? await Task.sleep(nanoseconds: 4_500_000_000); await refresh() }
            }
            return true
        } catch {
            self.error = UserFacingError(error, title: "Hug didn't send")
            return false
        }
    }

    func acknowledgeHug() async {
        incomingHug = nil
        try? await dataSource.markInteractionsRead()
    }

    // MARK: Status

    /// Live mode: sets my own status as clearly-labelled simulated data.
    /// Demo mode: drives the simulated partner (developer switcher).
    func setSimulatedStatus(_ status: PartnerStatus, forPartner: Bool) async {
        if forPartner, mode == .demo {
            demo.setPartnerStatus(status)
        } else {
            await perform("Couldn't set status") { try await $0.setSimulatedStatus(status) }
            return
        }
        await refresh()
    }

    var demoPartnerStatus: PartnerStatus { demo.partnerStatus }
    var demoSimulatesStale: Bool { demo.simulateStale }

    func setDemoStale(_ stale: Bool) async {
        demo.setSimulateStale(stale)
        await refresh()
    }

    func setDemoPartnerSharing(_ enabled: Bool) async {
        demo.setPartnerSharing(enabled)
        await refresh()
    }

    // MARK: Wearables

    /// Returns an authorization URL for live mode; nil means demo handled it.
    func beginWearableConnection(_ provider: WearableProvider) async -> URL? {
        do {
            let url = try await dataSource.beginWearableConnection(provider)
            if url == nil { await refresh() }
            return url
        } catch {
            self.error = UserFacingError(error, title: "Couldn't connect \(provider.displayName)")
            return nil
        }
    }

    func finishWearableConnection(callback: URL) async {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if items.first(where: { $0.name == "result" })?.value != "success" {
            let reason = items.first(where: { $0.name == "reason" })?.value ?? "The connection was not completed."
            error = UserFacingError("Wearable not connected", reason)
        }
        await refresh()
    }

    func disconnectWearable(_ provider: WearableProvider) async {
        await perform("Couldn't disconnect") { try await $0.disconnectWearable(provider) }
    }

    func syncNow() async {
        do { try await dataSource.requestSync() } catch { lastRefreshError = UserFacingError(error).message }
        await refresh()
    }

    // MARK: Reset

    func resetApp() async {
        await live?.signOut()
        demo.reset()
        defaults.removeObject(forKey: Keys.local)
        SharedSnapshotStore.clear()
        WidgetBridge.reload()
        profile = LocalProfile(displayName: "", creature: .default)
        pairing = .unpaired
        myStatus = nil
        wearables = []
        sharing = SharingPreferences()
        mode = .demo
        phase = .onboarding
    }

    // MARK: Helpers

    private func perform(_ title: String, _ op: (PocketBooDataSource) async throws -> Void) async {
        do {
            try await op(dataSource)
        } catch {
            self.error = UserFacingError(error, title: title)
        }
        await refresh()
    }

    // MARK: Local persistence (non-sensitive UI prefs only)

    private enum Keys { static let local = "pocketboo.app.local.v1" }

    private struct LocalState: Codable {
        var profile: LocalProfile?
        var mode: DataMode?
        var onboardingComplete = false
        var notificationPrefs: NotificationPreferences?
    }

    private static func loadLocal(_ defaults: UserDefaults) -> LocalState {
        guard let data = defaults.data(forKey: Keys.local),
              let state = try? JSONDecoder().decode(LocalState.self, from: data) else { return LocalState() }
        return state
    }

    private func persistLocal(onboardingComplete: Bool? = nil) {
        var state = Self.loadLocal(defaults)
        state.profile = profile
        state.mode = mode
        state.notificationPrefs = notificationPrefs
        if let onboardingComplete { state.onboardingComplete = onboardingComplete }
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Keys.local) }
    }
}
