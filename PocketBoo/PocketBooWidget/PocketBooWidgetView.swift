import SwiftUI
import WidgetKit

struct PocketBooWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PartnerEntry

    var body: some View {
        let p = entry.presentation
        Group {
            switch family {
            case .systemMedium: MediumPartnerWidget(entry: entry, presentation: p)
            default: SmallPartnerWidget(entry: entry, presentation: p)
            }
        }
        .foregroundStyle(PocketBooColors.textPrimary)
        .containerBackground(for: .widget) {
            StatusTheme.background(for: p.themePose)
        }
        .widgetURL(URL(string: "pocketboo://home"))
    }
}

// MARK: - Small

private struct SmallPartnerWidget: View {
    let entry: PartnerEntry
    let presentation: StatusPresentation

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(Brand.wordmark)
                    .font(Typography.micro)
                    .foregroundStyle(StatusTheme.tint(for: presentation.themePose))
                Spacer(minLength: 0)
                if entry.isSimulated { SimulatedPill() }
            }
            CharacterSceneView(identity: entry.creature, pose: presentation.pose, themePose: presentation.themePose,
                               animated: false, showsDecorations: true, showsBackground: false, spriteFraction: 0.92)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(presentation.headline)
                .font(Typography.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            UpdatedLabel(presentation: presentation)
                .font(Typography.micro)
                .foregroundStyle(PocketBooColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
    }
}

// MARK: - Medium

private struct MediumPartnerWidget: View {
    let entry: PartnerEntry
    let presentation: StatusPresentation

    var body: some View {
        HStack(spacing: 4) {
            CharacterSceneView(identity: entry.creature, pose: presentation.pose, themePose: presentation.themePose,
                               animated: false, showsDecorations: true, showsBackground: false, spriteFraction: 0.95)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Brand.wordmark)
                        .font(Typography.micro)
                        .foregroundStyle(StatusTheme.tint(for: presentation.themePose))
                    Spacer(minLength: 4)
                    if entry.isSimulated {
                        SimulatedPill()
                    } else {
                        Text("YOUR PERSON")
                            .font(Typography.eyebrow)
                            .tracking(1)
                            .foregroundStyle(PocketBooColors.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Text(entry.partnerName.uppercased())
                    .font(Typography.eyebrow)
                    .tracking(1)
                    .foregroundStyle(StatusTheme.tint(for: presentation.themePose))
                    .lineLimit(1)
                Text(presentation.headline)
                    .font(Typography.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text(presentation.message)
                    .font(Typography.caption)
                    .foregroundStyle(PocketBooColors.textSecondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                HStack {
                    Text("♡ thinking of you")
                        .foregroundStyle(PocketBooColors.heart)
                    Spacer(minLength: 4)
                    UpdatedLabel(presentation: presentation)
                        .foregroundStyle(PocketBooColors.textSecondary)
                }
                .font(Typography.micro)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
    }
}

// MARK: - Pieces

private struct UpdatedLabel: View {
    let presentation: StatusPresentation

    var body: some View {
        if let updatedAt = presentation.updatedAt {
            switch presentation.availability {
            case .live:
                Text("Updated \(updatedAt, style: .relative) ago")
            case .stale, .unavailable:
                Text("Last seen \(updatedAt, style: .relative) ago")
            case .paused, .noPartner:
                Text(presentation.message)
            }
        } else {
            Text(presentation.availability == .noPartner ? "Open to pair up" : "No updates yet")
        }
    }
}

private struct SimulatedPill: View {
    var body: some View {
        Text("DEMO")
            .font(Typography.eyebrow)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(PocketBooColors.simulated.opacity(0.18)))
            .foregroundStyle(PocketBooColors.simulated)
    }
}

#Preview(as: .systemSmall) {
    PocketBooPartnerWidget()
} timeline: {
    PartnerEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .systemMedium) {
    PocketBooPartnerWidget()
} timeline: {
    PartnerEntry(date: .now, snapshot: .placeholder)
}
