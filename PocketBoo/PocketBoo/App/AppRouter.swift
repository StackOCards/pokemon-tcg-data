import Observation
import SwiftUI

enum AppTab: Hashable { case home, together, settings }

/// Navigation state + deep links (pocketboo://home, pocketboo://invite?code=ABC123).
@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .home
    var pendingInviteCode: String?
    var showPairingSheet = false

    func handle(_ url: URL) {
        guard url.scheme == "pocketboo" else { return }
        switch url.host {
        case "home": tab = .home
        case "together": tab = .together
        case "invite":
            let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value
            pendingInviteCode = code
            showPairingSheet = true
        default: break
        }
    }
}

/// Onboarding sits outside the tab structure.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch model.phase {
            case .onboarding:
                OnboardingView()
                    .transition(.opacity)
            case .main:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: model.phase)
        .alert(item: Binding(get: { model.error }, set: { model.error = $0 })) { error in
            Alert(title: Text(error.title), message: Text(error.message), dismissButton: .default(Text("OK")))
        }
        // Light foreground polling. The widget is refreshed from here too.
        .task(id: scenePhase) {
            guard scenePhase == .active, model.phase == .main else { return }
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
            }
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            TogetherView()
                .tabItem { Label("Together", systemImage: "heart.fill") }
                .tag(AppTab.together)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .sheet(isPresented: $router.showPairingSheet) {
            NavigationStack { PairingView(initialCode: router.pendingInviteCode, onDone: { router.showPairingSheet = false }) }
        }
        .overlay(alignment: .top) {
            if let hug = model.incomingHug {
                HugBanner(hug: hug) { Task { await model.acknowledgeHug() } }
                    .padding(.horizontal, Spacing.md)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45), value: model.incomingHug)
    }
}
