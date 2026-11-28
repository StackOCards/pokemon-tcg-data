import SwiftUI

/// Selectable creature tile for the character picker.
struct CharacterCard: View {
    let species: CreatureSpecies
    let color: CreatureColor
    let isSelected: Bool

    var body: some View {
        VStack(spacing: Spacing.xs) {
            CreatureSpriteView(identity: CreatureIdentity(species: species, color: color), pose: isSelected ? .awake : .idle)
                .frame(width: 72, height: 72)
            Text(species.displayName)
                .font(Typography.headline)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.md, style: .continuous)
                .fill(isSelected ? PocketBooColors.accentSoft : PocketBooColors.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.md, style: .continuous)
                .strokeBorder(isSelected ? PocketBooColors.accent : PocketBooColors.cardBorder, lineWidth: isSelected ? 2 : 1)
        )
        .foregroundStyle(PocketBooColors.textPrimary)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Row of color swatches for the selected species.
struct ColorSwatchPicker: View {
    let species: CreatureSpecies
    @Binding var selection: CreatureColor

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: 5), spacing: Spacing.xs) {
            ForEach(CreatureColor.allCases) { color in
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(Color(hex: color.bodyHex))
                        .frame(width: 34, height: 34)
                        .overlay(Circle().strokeBorder(Color(hex: SpriteData.variants[color.rawValue]?.outline ?? "000000").opacity(0.5), lineWidth: 1.5))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selection == color ? PocketBooColors.accent : .clear, lineWidth: 2.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.displayName)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }
}

/// Full character picker (species grid + color + live preview), used in
/// onboarding and Settings.
struct CharacterPicker: View {
    @Binding var creature: CreatureIdentity

    private let columns = [GridItem(.flexible(), spacing: Spacing.sm), GridItem(.flexible(), spacing: Spacing.sm),
                           GridItem(.flexible(), spacing: Spacing.sm)]

    var body: some View {
        VStack(spacing: Spacing.md) {
            CharacterSceneView(identity: creature, pose: .awake)
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.lg, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(creature.species.displayName).font(Typography.headline)
                        Text(creature.species.personality).font(Typography.caption)
                    }
                    .foregroundStyle(PocketBooColors.textPrimary)
                    .padding(Spacing.sm)
                }
                .id(creature.species)
                .transition(.scale(scale: 0.95).combined(with: .opacity))

            LazyVGrid(columns: columns, spacing: Spacing.sm) {
                ForEach(CreatureSpecies.allCases) { species in
                    Button {
                        withAnimation(.spring(duration: 0.35)) {
                            let keepColor = creature.color != creature.species.defaultColor
                            creature = CreatureIdentity(species: species, color: keepColor ? creature.color : species.defaultColor,
                                                        name: creature.name == creature.species.displayName ? nil : creature.name)
                        }
                    } label: {
                        CharacterCard(species: species, color: species == creature.species ? creature.color : species.defaultColor,
                                      isSelected: species == creature.species)
                    }
                    .buttonStyle(.plain)
                }
            }

            ColorSwatchPicker(species: creature.species, selection: Binding(
                get: { creature.color },
                set: { creature.color = $0 }))
        }
    }
}

/// A faithful mini-render of the home-screen widget for onboarding/settings.
struct WidgetPreview: View {
    let identity: CreatureIdentity
    let presentation: StatusPresentation
    var partnerName = "Your Boo"

    var body: some View {
        HStack(spacing: 4) {
            CharacterSceneView(identity: identity, pose: presentation.pose, themePose: presentation.themePose,
                               animated: false, showsBackground: false, spriteFraction: 0.95)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 4) {
                BrandMark(tint: StatusTheme.tint(for: presentation.themePose))
                Spacer(minLength: 0)
                Text(partnerName.uppercased()).font(Typography.eyebrow).tracking(1)
                    .foregroundStyle(StatusTheme.tint(for: presentation.themePose))
                Text(presentation.headline).font(Typography.headline).lineLimit(2)
                Text(presentation.message).font(Typography.caption)
                    .foregroundStyle(PocketBooColors.textSecondary).lineLimit(2)
                Spacer(minLength: 0)
                Text("♡ thinking of you").font(Typography.micro).foregroundStyle(PocketBooColors.heart)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(height: 155)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(StatusTheme.background(for: presentation.themePose))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        )
        .foregroundStyle(PocketBooColors.textPrimary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Widget preview: \(presentation.headline)")
    }
}

/// Wearable provider row with connect/disconnect.
struct ConnectionCard: View {
    let info: WearableProviderInfo
    let connection: WearableConnection?
    let onConnect: () -> Void
    let onDisconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(info.provider.displayName).font(Typography.title)
                Spacer()
                stateBadge
            }
            Text(info.tagline).font(Typography.callout).foregroundStyle(PocketBooColors.textSecondary)
            if let lastSynced = connection?.lastSyncedAt {
                Text("Last synced \(lastSynced, style: .relative) ago").font(Typography.caption)
                    .foregroundStyle(PocketBooColors.textSecondary)
            }
            if let error = connection?.lastError, connection?.state == .error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(Typography.caption).foregroundStyle(PocketBooColors.warning)
            }
            Text(info.limitations).font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
            if connection != nil {
                SecondaryButton(title: "Disconnect", systemImage: "xmark.circle", action: onDisconnect)
            } else {
                PrimaryButton(title: "Connect \(info.provider.displayName)", systemImage: "link", action: onConnect)
            }
        }
        .cardStyle()
        .foregroundStyle(PocketBooColors.textPrimary)
    }

    @ViewBuilder private var stateBadge: some View {
        switch connection?.state {
        case .connected:
            Label("Connected", systemImage: "checkmark.circle.fill").font(Typography.caption).foregroundStyle(PocketBooColors.success)
        case .error:
            Label("Needs attention", systemImage: "exclamationmark.circle.fill").font(Typography.caption).foregroundStyle(PocketBooColors.warning)
        default:
            Text("Not connected").font(Typography.caption).foregroundStyle(PocketBooColors.textSecondary)
        }
    }
}
