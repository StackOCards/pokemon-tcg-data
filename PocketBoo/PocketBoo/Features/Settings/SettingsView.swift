import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var confirmUnlink = false
    @State private var confirmReset = false
    @State private var showAccount = false

    var body: some View {
        NavigationStack {
            List {
                profileSection
                partnerSection
                privacySection
                wearablesSection
                notificationsSection
                accountSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .pocketBooBackground()
            .navigationTitle("Settings")
            .foregroundStyle(PocketBooColors.textPrimary)
            .confirmationDialog("Unlink your Boo?", isPresented: $confirmUnlink, titleVisibility: .visible) {
                Button("Unlink", role: .destructive) { Task { await model.unlinkPartner() } }
            } message: {
                Text("You'll stop seeing each other's creatures right away. You can pair again any time.")
            }
            .confirmationDialog("Reset PocketBoo on this device?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { Task { await model.resetApp() } }
            } message: {
                Text("Signs out, clears local data and the widget, and restarts onboarding.")
            }
            .sheet(isPresented: $showAccount) {
                NavigationStack { AccountView(onDone: { showAccount = false }) }
            }
        }
    }

    // MARK: Sections

    private var profileSection: some View {
        Section {
            NavigationLink {
                CharacterEditorView()
            } label: {
                HStack(spacing: Spacing.sm) {
                    CreatureSpriteView(identity: model.profile.creature, pose: .awake)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.profile.creature.name).font(Typography.headline)
                        Text("\(model.profile.creature.species.displayName) · \(model.profile.creature.color.displayName)")
                            .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
                    }
                }
            }
        } header: {
            Text("Your creature")
        }
    }

    @ViewBuilder private var partnerSection: some View {
        Section {
            switch model.pairing {
            case .paired(let partner):
                HStack(spacing: Spacing.sm) {
                    CreatureSpriteView(identity: partner.creature, pose: .idle).frame(width: 40, height: 40)
                    VStack(alignment: .leading) {
                        Text(partner.displayName).font(Typography.headline)
                        Text(partner.sharingEnabled ? "Sharing with you" : "Has paused sharing")
                            .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
                    }
                }
                Button("Unlink partner", role: .destructive) { confirmUnlink = true }
            case .invitePending(let code):
                LabeledContent("Invite code", value: code)
                Button("Share or enter a code") { router.showPairingSheet = true }
                Button("Cancel invite", role: .destructive) { Task { await model.unlinkPartner() } }
            case .unpaired:
                Button("Pair with your person") { router.showPairingSheet = true }
            }
        } header: {
            Text("Your person")
        }
    }

    private var privacySection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { model.sharing.sharingEnabled },
                set: { v in var p = model.sharing; p.sharingEnabled = v; Task { await model.updateSharing(p) } })) {
                Label("Share my status", systemImage: model.sharing.sharingEnabled ? "eye.fill" : "pause.circle.fill")
            }
            NavigationLink {
                PrivacySettingsView()
            } label: {
                Label("What I share", systemImage: "hand.raised.fill")
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text(model.sharing.sharingEnabled
                 ? "Turn this off any time to pause sharing instantly. Your Boo will see that you're taking a privacy break."
                 : "Sharing is paused. Your Boo can't see your status.")
        }
    }

    private var wearablesSection: some View {
        Section {
            NavigationLink {
                ConnectionSettingsView()
            } label: {
                HStack {
                    Label("Wearables", systemImage: "applewatch.radiowaves.left.and.right")
                    Spacer()
                    Text(model.wearables.filter(\.isConnected).map(\.provider.displayName).joined(separator: ", ").ifEmpty("None"))
                        .foregroundStyle(PocketBooColors.textSecondary)
                }
            }
        } header: {
            Text("Connections")
        }
    }

    private var notificationsSection: some View {
        @Bindable var model = model
        return Section {
            Toggle("My Boo wakes up", isOn: $model.notificationPrefs.partnerWakes)
            Toggle("My Boo starts a workout", isOn: $model.notificationPrefs.partnerExercises)
            Toggle("I get a hug", isOn: $model.notificationPrefs.hugs)
        } header: {
            Text("Notifications")
        } footer: {
            Text("PocketBoo never notifies you about stress — it's only an inference. Notifications arrive when the app gets a chance to refresh.")
        }
    }

    private var accountSection: some View {
        Section {
            LabeledContent("Mode", value: model.isDemo ? "Demo (simulated)" : "Live")
            if model.isSignedIn, let email = model.accountEmail {
                LabeledContent("Signed in as", value: email)
                Menu("Set my status (simulated)") {
                    ForEach(PartnerStatus.allCases) { status in
                        Button(status.label) { Task { await model.setSimulatedStatus(status, forPartner: false) } }
                    }
                }
                Button("Sign out", role: .destructive) { Task { await model.signOut() } }
            } else {
                Button(model.liveAvailable ? "Sign in or create account" : "Live mode not configured") { showAccount = true }
                    .disabled(!model.liveAvailable)
            }
        } header: {
            Text("Account")
        } footer: {
            if model.isSignedIn {
                Text("Simulated status is for testing without a wearable. Your Boo sees it labelled “Simulated”. It's unavailable while a wearable is connected.")
            }
        }
    }

    private var aboutSection: some View {
        Section {
            NavigationLink("Add the widget") {
                ScrollView { WidgetGuideContent().padding(Spacing.md) }.pocketBooBackground()
            }
            Button("Reset app on this device", role: .destructive) { confirmReset = true }
        } footer: {
            Text("PocketBoo shows simple statuses, never raw health data. Statuses are best-effort inferences from your wearable and can be delayed.")
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// Edit species, color and name.
struct CharacterEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CreatureIdentity = .default
    @State private var name = ""
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                CharacterPicker(creature: $draft)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SectionHeader(title: "Name")
                    TextField("Creature name", text: $name)
                        .textInputAutocapitalization(.words)
                        .font(Typography.headline)
                        .padding(Spacing.sm)
                        .background(RoundedRectangle(cornerRadius: CornerRadius.sm).fill(PocketBooColors.card))
                }
                PrimaryButton(title: "Save", systemImage: "checkmark") {
                    model.updateCreature(CreatureIdentity(species: draft.species, color: draft.color, name: name))
                    dismiss()
                }
            }
            .padding(Spacing.md)
        }
        .pocketBooBackground()
        .navigationTitle("Your creature")
        .onAppear {
            guard !loaded else { return }
            draft = model.profile.creature
            name = model.profile.creature.name
            loaded = true
        }
    }
}
