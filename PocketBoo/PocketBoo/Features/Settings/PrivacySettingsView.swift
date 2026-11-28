import SwiftUI

/// Fine-grained sharing. Off-by-default for recovery and stress.
struct PrivacySettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                toggle("Share my status", "Master switch. Off = paused.", \.sharingEnabled)
            }
            Section {
                toggle("Sleep & wake-ups", "Sleeping, awake", \.shareSleep)
                toggle("Activity", "Exercising, awake after a workout", \.shareActivity)
                toggle("Recovery", "Resting on low-recovery days", \.shareRecovery)
                toggle("Stress (inferred)", "A gentle “might need a hug” — never a diagnosis", \.shareStress)
            } header: {
                Text("What your Boo can see")
            } footer: {
                Text("Hidden categories look like “Waiting for an update” to your Boo. PocketBoo never shares raw metrics like heart rate, HRV or scores — only your creature's simple status.")
            }
            .disabled(!model.sharing.sharingEnabled)
        }
        .scrollContentBackground(.hidden)
        .pocketBooBackground()
        .navigationTitle("What I share")
    }

    private func toggle(_ title: String, _ subtitle: String, _ keyPath: WritableKeyPath<SharingPreferences, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { model.sharing[keyPath: keyPath] },
            set: { v in var p = model.sharing; p[keyPath: keyPath] = v; Task { await model.updateSharing(p) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.headline)
                Text(subtitle).font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
            }
        }
        .tint(PocketBooColors.accent)
    }
}
