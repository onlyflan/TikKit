import SwiftUI

@main
struct TikKitApp: App {
    @State private var historyStore: HistoryStore
    @State private var appState: AppState
    @State private var vaultStore = VaultStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let history = HistoryStore()
        _historyStore = State(initialValue: history)
        _appState = State(initialValue: AppState(historyStore: history))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(vaultStore)
                .environment(historyStore)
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
