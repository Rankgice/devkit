import SwiftUI

@main
struct ECSDevKitApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            MainView()
                .environment(appState)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarIcon)
                    .symbolRenderingMode(.hierarchical)
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIcon: String {
        let running = appState.runningCount
        if running == 0 { return "hammer" }
        if running == appState.selectedCount { return "hammer.fill" }
        return "hammer.fill"
    }
}
