import SwiftUI
import WidgetKit

@main
struct PocketBooWidgetBundle: WidgetBundle {
    var body: some Widget {
        PocketBooPartnerWidget()
    }
}

/// The partner-first home-screen widget: a little window into your person's day.
struct PocketBooPartnerWidget: Widget {
    let kind = SharedSnapshotStore.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PartnerTimelineProvider()) { entry in
            PocketBooWidgetView(entry: entry)
        }
        .configurationDisplayName("Your Boo")
        .description("Your partner's creature, living on your home screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct PartnerEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?

    var presentation: StatusPresentation {
        guard let partner = snapshot?.partner else {
            return StatusPresentation(snapshot: nil, hasPartner: false, now: date)
        }
        return StatusPresentation(snapshot: partner.status, sharingPaused: partner.sharingPaused, now: date)
    }

    /// Partner's creature, or the user's own as a friendly placeholder.
    var creature: CreatureIdentity {
        snapshot?.partner?.creature ?? snapshot?.me ?? .default
    }

    var partnerName: String { snapshot?.partner?.displayName ?? "Your Boo" }
    var isSimulated: Bool { (snapshot?.isDemoMode ?? false) || presentation.isSimulated }
}

/// The widget never talks to WHOOP/Oura or the backend. It only reads the
/// sanitized snapshot the app wrote into the App Group container.
struct PartnerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PartnerEntry {
        PartnerEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (PartnerEntry) -> Void) {
        let snapshot = context.isPreview ? (SharedSnapshotStore.load() ?? .placeholder) : SharedSnapshotStore.load()
        completion(PartnerEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PartnerEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedSnapshotStore.load()
        var entries = [PartnerEntry(date: now, snapshot: snapshot)]

        // Pre-compute entries for the moments the data crosses a freshness
        // threshold, so "Updated…" honestly turns into "Last seen…" even if
        // the app can't refresh. No timers, no polling inside the widget.
        if let updatedAt = snapshot?.partner?.status?.updatedAt {
            for date in StatusFreshness.transitionDates(updatedAt: updatedAt, after: now) {
                entries.append(PartnerEntry(date: date, snapshot: snapshot))
            }
        }
        // Ask for another look in ~30 min; iOS decides when it actually happens.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}
