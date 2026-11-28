import SwiftUI

/// Developer-only control for demo mode: drive the simulated partner
/// through every status and the stale/paused states.
struct DemoStatusSwitcher: View {
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: Spacing.xs)]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                SectionHeader(title: "Demo · status simulator")
                SimulatedBadge()
            }
            if model.partner == nil {
                Button("Pair with demo partner") { model.pairWithDemoPartner() }
                    .buttonStyle(SecondaryButtonStyle())
            } else {
                LazyVGrid(columns: columns, spacing: Spacing.xs) {
                    ForEach(PartnerStatus.allCases) { status in
                        let selected = model.demoPartnerStatus == status && !model.demoSimulatesStale
                        Button {
                            Task { await model.setSimulatedStatus(status, forPartner: true) }
                        } label: {
                            Label(status.label, systemImage: status.symbolName)
                                .font(Typography.caption)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: CornerRadius.sm, style: .continuous)
                                        .fill(selected ? StatusTheme.background(for: status.pose) : PocketBooColors.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: CornerRadius.sm, style: .continuous)
                                        .strokeBorder(selected ? StatusTheme.tint(for: status.pose) : PocketBooColors.cardBorder)
                                )
                                .foregroundStyle(selected ? StatusTheme.tint(for: status.pose) : PocketBooColors.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Toggle("Simulate stale data (2.5h old)", isOn: Binding(
                    get: { model.demoSimulatesStale },
                    set: { v in Task { await model.setDemoStale(v) } }))
                Toggle("Partner is sharing", isOn: Binding(
                    get: { model.partner?.sharingEnabled ?? true },
                    set: { v in Task { await model.setDemoPartnerSharing(v) } }))
            }
            Text("Demo data is simulated and labelled everywhere it appears, including the widget.")
                .font(Typography.caption)
                .foregroundStyle(PocketBooColors.textSecondary)
        }
        .font(Typography.callout)
        .tint(PocketBooColors.accent)
        .foregroundStyle(PocketBooColors.textPrimary)
        .cardStyle()
    }
}
