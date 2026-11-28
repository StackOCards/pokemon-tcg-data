import SwiftUI

/// Pill showing the current status ("Sleeping", "Active"...) or availability.
struct StatusBadge: View {
    let presentation: StatusPresentation

    var body: some View {
        let pose = presentation.themePose
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(label)
        }
        .font(Typography.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(StatusTheme.background(for: pose)))
        .overlay(Capsule().strokeBorder(StatusTheme.tint(for: pose).opacity(0.25)))
        .foregroundStyle(StatusTheme.tint(for: pose))
        .accessibilityElement(children: .combine)
    }

    private var label: String {
        switch presentation.availability {
        case .live: return presentation.status.label
        case .stale: return "Last seen · \(presentation.status.label)"
        case .unavailable: return "No recent update"
        case .paused: return "Sharing paused"
        case .noPartner: return "Not paired"
        }
    }

    private var symbol: String {
        switch presentation.availability {
        case .live, .stale: return presentation.status.symbolName
        case .unavailable: return "questionmark.circle.fill"
        case .paused: return "pause.circle.fill"
        case .noPartner: return "heart.slash.fill"
        }
    }
}

/// "Updated 2m ago" with an honest freshness dot.
struct FreshnessLabel: View {
    let presentation: StatusPresentation

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            if let updatedAt = presentation.updatedAt {
                if presentation.availability == .live {
                    Text("Updated \(updatedAt, style: .relative) ago")
                } else {
                    Text("Last seen \(updatedAt, style: .relative) ago")
                }
            } else {
                Text("No updates yet")
            }
        }
        .font(Typography.caption)
        .foregroundStyle(PocketBooColors.textSecondary)
    }

    private var dotColor: Color {
        switch presentation.freshness {
        case .fresh: return PocketBooColors.success
        case .aging: return PocketBooColors.warning
        case .stale, .unavailable: return PocketBooColors.textSecondary.opacity(0.5)
        }
    }
}

struct SimulatedBadge: View {
    var body: some View {
        Label("Simulated", systemImage: "wand.and.stars")
            .font(Typography.micro)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(PocketBooColors.simulated.opacity(0.14)))
            .foregroundStyle(PocketBooColors.simulated)
            .accessibilityLabel("Simulated data")
    }
}

struct EmptyStateView: View {
    let identity: CreatureIdentity
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Spacing.md) {
            CharacterSceneView(identity: identity, pose: .unknown, themePose: .idle)
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
            Text(title).font(Typography.title)
            Text(message)
                .font(Typography.body)
                .foregroundStyle(PocketBooColors.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                PrimaryButton(title: actionTitle, systemImage: "heart.fill", action: action)
            }
        }
        .cardStyle(padding: Spacing.lg)
    }
}

struct HugBanner: View {
    let hug: PartnerInteraction
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: Spacing.sm) {
            PixelDecorationView(name: "heart").frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your Boo sent you a hug ♡").font(Typography.headline)
                Text(hug.createdAt, style: .relative).font(Typography.caption)
                    .foregroundStyle(PocketBooColors.textSecondary)
            }
            Spacer()
            Button("Aww", action: onDismiss)
                .font(Typography.headline)
                .foregroundStyle(PocketBooColors.accent)
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous)
                .fill(PocketBooColors.card)
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        )
        .foregroundStyle(PocketBooColors.textPrimary)
    }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(Typography.eyebrow)
            .tracking(1.2)
            .foregroundStyle(PocketBooColors.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
