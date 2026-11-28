import BackgroundTasks
import Foundation
import UserNotifications
import WidgetKit

/// App → widget hand-off via the App Group container.
enum WidgetBridge {
    private static var lastPublished: WidgetSnapshot?

    static func publish(_ snapshot: WidgetSnapshot) {
        // Compare ignoring writtenAt so we don't burn the widget reload budget.
        var comparable = snapshot
        comparable.writtenAt = lastPublished?.writtenAt ?? snapshot.writtenAt
        SharedSnapshotStore.save(snapshot)
        guard comparable != lastPublished else { return }
        lastPublished = snapshot
        reload()
    }

    static func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind: SharedSnapshotStore.widgetKind)
    }
}

/// Opportunistic background refresh. iOS decides if/when this runs — it is
/// a best effort, never a real-time guarantee.
enum BackgroundRefresh {
    static let identifier = "com.pocketboo.refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Local notifications for the few moments that matter (wake, workout, hug).
/// Remote push (APNs) is a planned follow-up — see BUILD_STATUS.md.
struct NotificationService {
    func ensureAuthorizedIfNeeded(_ prefs: NotificationPreferences) async {
        guard prefs.partnerWakes || prefs.partnerExercises || prefs.hugs else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    func post(title: String, body: String, id: String) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
