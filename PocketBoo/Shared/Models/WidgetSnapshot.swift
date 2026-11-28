import Foundation

/// The *only* data the widget ever sees: a minimal, sanitized view of the
/// partner. No tokens, no raw health metrics.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Partner: Codable, Equatable, Sendable {
        var displayName: String
        var creature: CreatureIdentity
        var status: PartnerStatusSnapshot?
        var sharingPaused: Bool
    }

    var partner: Partner?
    var me: CreatureIdentity?
    var isDemoMode: Bool
    /// When the app wrote this snapshot (last successful app-side refresh).
    var writtenAt: Date

    static let placeholder = WidgetSnapshot(
        partner: Partner(
            displayName: "Your Boo",
            creature: CreatureIdentity(species: .bun, color: .rose, name: "Bun"),
            status: PartnerStatusSnapshot(userId: nil, status: .sleeping, confidence: 0.9, source: .simulated,
                                          observedAt: Date(), updatedAt: Date()),
            sharingPaused: false),
        me: nil,
        isDemoMode: true,
        writtenAt: Date())
}
