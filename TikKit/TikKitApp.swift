import SwiftUI

@main
struct TikKitApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var vaultStore = VaultStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(vaultStore)
                .onOpenURL { url in
                    appState.handleIncomingDeepLink(url)
                }
                .onAppear {
                    appState.checkClipboardForSmartBanner()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        appState.checkClipboardForSmartBanner()
                    }
                }
        }
    }
}
