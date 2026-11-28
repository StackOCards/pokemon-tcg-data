import AuthenticationServices
import SwiftUI

struct ConnectionSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                WearableConnectionsList()
                if model.wearables.contains(where: \.isConnected) {
                    SecondaryButton(title: "Sync now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await model.syncNow() }
                    }
                }
                Text("Either partner can connect either device. Your tokens stay on PocketBoo's server — never on this phone or in the widget.")
                    .font(Typography.caption)
                    .foregroundStyle(PocketBooColors.textSecondary)
            }
            .padding(Spacing.md)
        }
        .pocketBooBackground()
        .navigationTitle("Wearables")
    }
}

/// WHOOP + Oura cards with the OAuth hand-off. Shared by onboarding and Settings.
struct WearableConnectionsList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var confirmDisconnect: WearableProvider?

    var body: some View {
        VStack(spacing: Spacing.md) {
            if model.isDemo {
                Label("Demo mode: connecting simulates a wearable. No real data is read.", systemImage: "wand.and.stars")
                    .font(Typography.caption)
                    .foregroundStyle(PocketBooColors.simulated)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(WearableProviderInfo.all) { info in
                ConnectionCard(info: info, connection: model.connection(for: info.provider),
                               onConnect: { Task { await connect(info.provider) } },
                               onDisconnect: { confirmDisconnect = info.provider })
            }
        }
        .confirmationDialog("Disconnect \(confirmDisconnect?.displayName ?? "")?",
                            isPresented: Binding(get: { confirmDisconnect != nil }, set: { if !$0 { confirmDisconnect = nil } }),
                            titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                if let p = confirmDisconnect { Task { await model.disconnectWearable(p) } }
            }
        } message: {
            Text("PocketBoo will revoke access and delete its stored credentials. Your creature will show “off the radar” until you reconnect.")
        }
    }

    private func connect(_ provider: WearableProvider) async {
        guard let url = await model.beginWearableConnection(provider) else { return }
        do {
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: "pocketboo",
                                                          preferredBrowserSession: .ephemeral)
            await model.finishWearableConnection(callback: callback)
        } catch {
            // User cancelled the sheet — nothing to do.
        }
    }
}
