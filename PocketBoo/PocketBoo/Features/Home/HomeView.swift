import SwiftUI

/// Pure presentation for Home, derived from AppModel. No side effects.
struct HomeViewModel {
    enum Content {
        case partner(PartnerInfo, StatusPresentation)
        case invitePending(code: String)
        case unpaired
    }

    let content: Content
    let isDemo: Bool
    let lastRefreshError: String?
    let myCreature: CreatureIdentity
    let sharingEnabled: Bool

    @MainActor
    init(model: AppModel, now: Date = Date()) {
        switch model.pairing {
        case .paired(let partner): content = .partner(partner, model.partnerPresentation(now: now))
        case .invitePending(let code): content = .invitePending(code: code)
        case .unpaired: content = .unpaired
        }
        isDemo = model.isDemo
        lastRefreshError = model.lastRefreshError
        myCreature = model.profile.creature
        sharingEnabled = model.sharing.sharingEnabled
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack {
            // Re-evaluate every 30s so relative freshness copy stays honest.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let vm = HomeViewModel(model: model, now: context.date)
                ScrollView {
                    VStack(spacing: Spacing.lg) {
                        content(vm)
                        if vm.isDemo {
                            DemoStatusSwitcher()
                        }
                        MySharingRow(creature: vm.myCreature, sharingEnabled: vm.sharingEnabled)
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.bottom, Spacing.xl)
                }
                .refreshable { await model.syncNow() }
            }
            .pocketBooBackground()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(Brand.wordmark).font(Typography.brand).foregroundStyle(PocketBooColors.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if model.isRefreshing { ProgressView() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private func content(_ vm: HomeViewModel) -> some View {
        switch vm.content {
        case .partner(let partner, let presentation):
            PartnerStatusCard(partner: partner, presentation: presentation, refreshError: vm.lastRefreshError)
        case .invitePending(let code):
            InvitePendingCard(code: code, creature: vm.myCreature)
        case .unpaired:
            EmptyStateView(identity: vm.myCreature, title: "No Boo yet",
                           message: "Pair with your person to see their creature here and on your home screen.",
                           actionTitle: "Pair with your person") {
                router.pendingInviteCode = nil
                router.showPairingSheet = true
            }
        }
    }
}

/// The hero: your partner's creature, big, in its scene.
struct PartnerStatusCard: View {
    let partner: PartnerInfo
    let presentation: StatusPresentation
    let refreshError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "Your person")
                    Text(partner.displayName).font(Typography.display)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer()
                if presentation.isSimulated { SimulatedBadge() }
            }

            CharacterSceneView(identity: partner.creature, pose: presentation.pose, themePose: presentation.themePose)
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.xl, style: .continuous))
                .overlay(alignment: .topLeading) {
                    StatusBadge(presentation: presentation).padding(Spacing.sm)
                }
                .saturation(presentation.availability == .live ? 1 : 0.6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(partner.creature.name) — \(presentation.headline)")

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(presentation.headline).font(Typography.title)
                Text(presentation.message).font(Typography.body).foregroundStyle(PocketBooColors.textSecondary)
            }

            HStack {
                FreshnessLabel(presentation: presentation)
                Spacer()
                if let source = presentation.sourceName {
                    Label(source, systemImage: presentation.isSimulated ? "wand.and.stars" : "applewatch.radiowaves.left.and.right")
                        .font(Typography.caption)
                        .foregroundStyle(PocketBooColors.textSecondary)
                }
            }

            if let refreshError {
                Label("Couldn't refresh: \(refreshError)", systemImage: "wifi.exclamationmark")
                    .font(Typography.caption)
                    .foregroundStyle(PocketBooColors.warning)
            }
        }
        .foregroundStyle(PocketBooColors.textPrimary)
        .cardStyle()
    }
}

struct InvitePendingCard: View {
    let code: String
    let creature: CreatureIdentity

    var body: some View {
        VStack(spacing: Spacing.md) {
            CharacterSceneView(identity: creature, pose: .idle)
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
            Text("Waiting for your Boo").font(Typography.title)
            Text("Share this code with your person. Once they accept, you'll see each other's creatures.")
                .font(Typography.body).foregroundStyle(PocketBooColors.textSecondary).multilineTextAlignment(.center)
            InviteCodeView(code: code)
        }
        .foregroundStyle(PocketBooColors.textPrimary)
        .cardStyle(padding: Spacing.lg)
    }
}

struct InviteCodeView: View {
    let code: String

    var body: some View {
        VStack(spacing: Spacing.sm) {
            Text(code)
                .font(.system(size: 34, weight: .heavy, design: .monospaced))
                .tracking(6)
                .foregroundStyle(PocketBooColors.accent)
                .textSelection(.enabled)
                .accessibilityLabel("Invite code \(code.map(String.init).joined(separator: " "))")
            ShareLink(item: URL(string: "pocketboo://invite?code=\(code)")!,
                      message: Text("Be my Boo? 💕 Open PocketBoo and enter code \(code)")) {
                Label("Share invite", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}

private struct MySharingRow: View {
    let creature: CreatureIdentity
    let sharingEnabled: Bool

    var body: some View {
        HStack(spacing: Spacing.sm) {
            CreatureSpriteView(identity: creature, pose: .idle).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("You're \(creature.name)").font(Typography.headline)
                Text(sharingEnabled ? "Your Boo can see your creature's status." : "Sharing is paused — your Boo sees a privacy break.")
                    .font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
            }
            Spacer()
            Image(systemName: sharingEnabled ? "eye.fill" : "eye.slash.fill")
                .foregroundStyle(sharingEnabled ? PocketBooColors.success : PocketBooColors.textSecondary)
        }
        .foregroundStyle(PocketBooColors.textPrimary)
        .cardStyle()
    }
}
