import SwiftUI

/// Short, skippable onboarding. Wearable authorization comes *after* the
/// user understands the product, and demo mode is always available.
struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case welcome, creature, name, account, pair, wearable, sharing, widget
    }

    @Environment(AppModel.self) private var model
    @State private var step: Step = .welcome
    @State private var creature = CreatureIdentity.default
    @State private var creatureName = ""
    @State private var displayName = ""

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome {
                header
            }
            ScrollView {
                VStack(spacing: Spacing.lg) {
                    content
                }
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.lg)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(PocketBooColors.textPrimary)
        .pocketBooBackground()
        .animation(.spring(duration: 0.4), value: step)
        .onAppear {
            creature = model.profile.creature
            displayName = model.profile.displayName
        }
    }

    private var header: some View {
        HStack {
            Button {
                if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
            } label: {
                Image(systemName: "chevron.left").font(.headline)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases.dropFirst(), id: \.self) { s in
                    Capsule()
                        .fill(s.rawValue <= step.rawValue ? PocketBooColors.accent : PocketBooColors.divider)
                        .frame(width: s == step ? 18 : 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, Spacing.xs)
        .foregroundStyle(PocketBooColors.accent)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: WelcomeStep { next() }
        case .creature: creatureStep
        case .name: nameStep
        case .account: AccountStep(onContinue: { next() })
        case .pair: pairStep
        case .wearable: wearableStep
        case .sharing: sharingStep
        case .widget: widgetStep
        }
    }

    private func next() {
        if let n = Step(rawValue: step.rawValue + 1) { step = n }
    }

    // MARK: Steps

    private var creatureStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Choose your creature", subtitle: "This is you. Your Boo will see it on their home screen.")
            CharacterPicker(creature: $creature)
            PrimaryButton(title: "This is me!", systemImage: "sparkles") { next() }
        }
    }

    private var nameStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Name your \(creature.species.displayName)", subtitle: "Give your creature a name, and tell us what to call you.")
            CharacterSceneView(identity: CreatureIdentity(species: creature.species, color: creature.color, name: creatureName), pose: .awake)
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
            VStack(spacing: Spacing.sm) {
                OnboardingField(title: "Creature name", placeholder: creature.species.displayName, text: $creatureName)
                OnboardingField(title: "Your name", placeholder: "What your Boo calls you", text: $displayName)
            }
            PrimaryButton(title: "Continue", systemImage: "arrow.right") {
                model.updateCreature(CreatureIdentity(species: creature.species, color: creature.color, name: creatureName))
                model.updateDisplayName(displayName.isEmpty ? (creatureName.isEmpty ? creature.species.displayName : creatureName) : displayName)
                next()
            }
        }
    }

    private var pairStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Invite your Boo", subtitle: "PocketBoo is for exactly two people. Both of you have to say yes.")
            if model.isDemo && model.partner == nil {
                VStack(spacing: Spacing.sm) {
                    CharacterSceneView(identity: DemoDataSource.demoPartner, pose: .awake)
                        .frame(height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
                    Text("In demo mode you'll pair with **\(DemoDataSource.demoPartnerName)**, a simulated partner you control.")
                        .font(Typography.callout).multilineTextAlignment(.center)
                    PrimaryButton(title: "Pair with \(DemoDataSource.demoPartnerName)", systemImage: "heart.fill") {
                        model.pairWithDemoPartner()
                        next()
                    }
                }
                .cardStyle()
            } else if model.partner != nil {
                Label("You're paired with \(model.partner?.displayName ?? "your Boo")!", systemImage: "heart.fill")
                    .font(Typography.headline).foregroundStyle(PocketBooColors.accent)
                PrimaryButton(title: "Continue", systemImage: "arrow.right") { next() }
            } else {
                PairingContent(initialCode: nil, onPaired: { next() })
            }
            Button("Skip for now") { next() }
                .font(Typography.callout)
                .foregroundStyle(PocketBooColors.textSecondary)
        }
    }

    private var wearableStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Connect your wearable",
                      subtitle: "Your creature naps when you sleep and gets the zoomies when you work out. WHOOP and Oura supported.")
            WearableConnectionsList()
            Button("I'll do this later") { next() }
                .font(Typography.callout)
                .foregroundStyle(PocketBooColors.textSecondary)
        }
    }

    private var sharingStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Share with your Boo?", subtitle: "Sharing is off until you turn it on. Pause it any time from Settings.")
            VStack(alignment: .leading, spacing: Spacing.sm) {
                PrivacyPoint(icon: "eye.fill", text: "Your Boo sees your creature's status — sleeping, awake, active, resting.")
                PrivacyPoint(icon: "lock.fill", text: "Never raw health data. No heart rate, HRV, scores or graphs.")
                PrivacyPoint(icon: "hand.raised.fill", text: "Recovery and stress are off by default. You choose.")
                PrivacyPoint(icon: "pause.circle.fill", text: "Pause sharing instantly whenever you want.")
            }
            .cardStyle()
            PrimaryButton(title: "Turn on sharing", systemImage: "heart.fill") {
                var prefs = model.sharing
                prefs.sharingEnabled = true
                Task { await model.updateSharing(prefs); next() }
            }
            Button("Not now") { next() }
                .font(Typography.callout)
                .foregroundStyle(PocketBooColors.textSecondary)
        }
    }

    private var widgetStep: some View {
        VStack(spacing: Spacing.lg) {
            StepTitle(title: "Put your Boo on your home screen", subtitle: "The widget is the best part.")
            WidgetGuideContent()
            PrimaryButton(title: "Let's go!", systemImage: "sparkles") { model.completeOnboarding() }
        }
    }
}

// MARK: - Pieces

private struct WelcomeStep: View {
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Spacer(minLength: Spacing.xl)
            ZStack {
                CharacterSceneView(identity: CreatureIdentity(species: .bun), pose: .awake, themePose: .idle)
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: CornerRadius.xl, style: .continuous))
            }
            HStack(spacing: Spacing.xs) {
                ForEach(CreatureSpecies.allCases.filter { $0 != .bun }) { s in
                    CreatureSpriteView(identity: CreatureIdentity(species: s), pose: .idle).frame(width: 48, height: 48)
                }
            }
            VStack(spacing: Spacing.sm) {
                Text("Welcome to PocketBoo").font(Typography.display).multilineTextAlignment(.center)
                Text("Your person, as a tiny creature that lives on your home screen. It naps when they sleep and gets the zoomies when they work out.")
                    .font(Typography.body)
                    .foregroundStyle(PocketBooColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            PrimaryButton(title: "Get started", systemImage: "heart.fill", action: onStart)
        }
    }
}

struct StepTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Text(title).font(Typography.title).multilineTextAlignment(.center)
            Text(subtitle).font(Typography.callout).foregroundStyle(PocketBooColors.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct OnboardingField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var isSecure = false
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: title)
            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                        .keyboardType(keyboard)
                        .textInputAutocapitalization(keyboard == .emailAddress ? .never : .words)
                        .autocorrectionDisabled(keyboard == .emailAddress)
                }
            }
            .font(Typography.headline)
            .padding(Spacing.sm)
            .background(RoundedRectangle(cornerRadius: CornerRadius.sm, style: .continuous).fill(PocketBooColors.card))
            .overlay(RoundedRectangle(cornerRadius: CornerRadius.sm, style: .continuous).strokeBorder(PocketBooColors.cardBorder))
        }
    }
}

private struct PrivacyPoint: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            Image(systemName: icon).foregroundStyle(PocketBooColors.accent).frame(width: 22)
            Text(text).font(Typography.callout)
        }
    }
}

/// Widget setup instructions + live preview of the user's own creature.
struct WidgetGuideContent: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Spacing.md) {
            let partner = model.partner
            WidgetPreview(identity: partner?.creature ?? model.profile.creature,
                          presentation: partner != nil ? model.partnerPresentation()
                            : StatusPresentation(snapshot: PartnerStatusSnapshot(status: .sleeping, observedAt: .now, updatedAt: .now)),
                          partnerName: partner?.displayName ?? "Your Boo")
            VStack(alignment: .leading, spacing: Spacing.sm) {
                GuideRow(n: 1, text: "Touch and hold an empty spot on your Home Screen until the apps jiggle.")
                GuideRow(n: 2, text: "Tap **Edit** (or **+**) in the top corner, then search for **PocketBoo**.")
                GuideRow(n: 3, text: "Pick the small or medium size and tap **Add Widget**.")
                GuideRow(n: 4, text: "Your Boo's creature appears and updates whenever iOS lets it refresh.")
            }
            .cardStyle()
            Text("iOS decides when widgets refresh, so every widget shows when it was last updated. Old news is always labelled as old news.")
                .font(Typography.caption)
                .foregroundStyle(PocketBooColors.textSecondary)
                .multilineTextAlignment(.center)
        }
    }
}

private struct GuideRow: View {
    let n: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            Text("\(n)")
                .font(Typography.caption.weight(.heavy))
                .frame(width: 24, height: 24)
                .background(Circle().fill(PocketBooColors.accentSoft))
                .foregroundStyle(PocketBooColors.accent)
            Text(text).font(Typography.callout)
        }
    }
}
