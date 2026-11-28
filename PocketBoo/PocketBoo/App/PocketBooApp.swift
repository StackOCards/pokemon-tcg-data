import SwiftUI

@main
struct PocketBooApp: App {
    @State private var model = AppModel()
    @State private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
                .tint(PocketBooColors.accent)
                .onOpenURL { router.handle($0) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.publishWidgetSnapshot()
                BackgroundRefresh.schedule()
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await model.refresh()
        }
    }
}
