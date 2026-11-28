import SwiftUI

/// "Send a Hug" — creates an interaction event for your partner. It never
/// touches wearable data or status.
struct HugInteractionView: View {
    let send: () async -> Bool

    init(send: @escaping () async -> Bool) {
        self.send = send
    }

    @State private var isSending = false
    @State private var sentAt: Date?
    @State private var haptic = 0

    var body: some View {
        VStack(spacing: Spacing.sm) {
            PrimaryButton(title: sentAt == nil ? "Send a Hug" : "Send another hug", systemImage: "heart.fill", isLoading: isSending) {
                Task {
                    isSending = true
                    if await send() {
                        sentAt = Date()
                        haptic += 1
                    }
                    isSending = false
                }
            }
            .sensoryFeedback(.success, trigger: haptic)

            Group {
                if let sentAt {
                    Text("Hug sent \(sentAt, style: .relative) ago ♡")
                } else {
                    Text("Thinking of your Boo? Let them know.")
                }
            }
            .font(Typography.caption)
            .foregroundStyle(PocketBooColors.textSecondary)
        }
        .cardStyle()
    }
}
