import SwiftUI

@main
struct RAMTachApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        // Menu bar item: tach needle + % used. Click for the full dashboard.
        MenuBarExtra {
            DashboardView()
                .environmentObject(state)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: menuSymbol)
                Text("\(Int(state.system.usedFraction * 100))%")
            }
        }
        .menuBarExtraStyle(.window)

        // Optional live panel that floats above other windows and updates every 3 seconds.
        Window("RAMTach", id: "live-panel") {
            DashboardView(isPanel: true)
                .environmentObject(state)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }

    /// A tach needle that climbs with RAM use; critical pressure keeps the alarm symbol.
    private var menuSymbol: String {
        if state.system.pressure == .critical { return state.system.pressure.symbol }
        let used = state.system.usedFraction
        let step = used >= 0.9 ? "100" : used >= 0.67 ? "67" : used >= 0.5 ? "50" : used >= 0.33 ? "33" : "0"
        return "gauge.with.dots.needle.\(step)percent"
    }
}
