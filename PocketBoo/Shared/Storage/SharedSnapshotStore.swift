import Foundation

enum AppGroup {
    /// Read from Info.plist (`PocketBooAppGroup`, set from Config/Base.xcconfig)
    /// so the app and widget always agree on the container.
    static var identifier: String {
        (Bundle.main.object(forInfoDictionaryKey: "PocketBooAppGroup") as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "group.com.pocketboo.shared"
    }

    static var defaults: UserDefaults {
        if let suite = UserDefaults(suiteName: identifier) { return suite }
        #if DEBUG
        print("⚠️ PocketBoo: App Group \(identifier) unavailable — widget will not see app data.")
        #endif
        return .standard
    }
}

/// Reads/writes the sanitized widget snapshot in the App Group container.
enum SharedSnapshotStore {
    private static let key = "pocketboo.widget.snapshot.v1"
    static let widgetKind = "PocketBooPartnerWidget"

    static func load() -> WidgetSnapshot? {
        guard let data = AppGroup.defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        AppGroup.defaults.set(data, forKey: key)
    }

    static func clear() {
        AppGroup.defaults.removeObject(forKey: key)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
