import SwiftUI

@main
struct TikKitApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .onOpenURL { url in
                    appState.handleIncomingDeepLink(url)
                }
        }
    }
}
