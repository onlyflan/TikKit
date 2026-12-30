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
                .onReceive(NotificationCenter.default.publisher(for: .tikkitShortcutCommand)) { _ in
                    appState.consumePendingShortcutCommand()
                }
                .onAppear {
                    appState.consumePendingShortcutCommand()
                    appState.checkClipboardForSmartBanner()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        appState.consumePendingShortcutCommand()
                        appState.checkClipboardForSmartBanner()
                    }
                }
        }
    }
}
