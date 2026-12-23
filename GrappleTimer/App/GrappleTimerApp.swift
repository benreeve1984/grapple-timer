import SwiftUI
import AppIntents

@main
struct GrappleTimerApp: App {
    @StateObject private var appCoordinator = AppCoordinator.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GrappleTimerShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appCoordinator)
                .onOpenURL { url in
                    appCoordinator.handleURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    appCoordinator.scenePhaseChanged(to: newPhase)
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var appCoordinator: AppCoordinator

    var body: some View {
        HomeView()
            .fullScreenCover(isPresented: $appCoordinator.showingSession) {
                SessionView(timerEngine: appCoordinator.timerEngine)
                    .environmentObject(appCoordinator)
            }
    }
}
