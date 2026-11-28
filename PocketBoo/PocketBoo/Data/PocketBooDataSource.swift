import Foundation

/// The seam between UI state and where data comes from. Demo and live
/// implementations never share code paths for data — production can't
/// silently fall back to fake data.
@MainActor
protocol PocketBooDataSource: AnyObject {
    var mode: DataMode { get }

    func loadState() async throws -> RemoteState
    func saveProfile(_ profile: LocalProfile) async throws

    // Pairing
    func createInvite() async throws -> String
    func acceptInvite(code: String) async throws
    func unlinkPartner() async throws

    // Privacy
    func updateSharing(_ prefs: SharingPreferences) async throws

    // Interactions
    func send(_ interaction: InteractionType) async throws
    func markInteractionsRead() async throws

    /// Sets *my own* status to an explicitly simulated value (labelled for my partner).
    func setSimulatedStatus(_ status: PartnerStatus) async throws

    // Wearables
    /// Returns the provider authorization URL to open in a web auth session.
    /// Demo mode returns nil and simulates a connection instead.
    func beginWearableConnection(_ provider: WearableProvider) async throws -> URL?
    func disconnectWearable(_ provider: WearableProvider) async throws
    func requestSync() async throws
}
