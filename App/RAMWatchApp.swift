import SwiftUI

@main
struct RAMWatchApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        // Menu bar item: icon + % used. Click for the full dashboard.
        MenuBarExtra {
            DashboardView()
                .environmentObject(state)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: state.system.pressure.symbol)
                Text("\(Int(state.system.usedFraction * 100))%")
            }
        }
        .menuBarExtraStyle(.window)

        // Optional live panel that floats above other windows and updates every 3 seconds.
        Window("RAM Watch", id: "live-panel") {
            DashboardView(isPanel: true)
                .environmentObject(state)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
