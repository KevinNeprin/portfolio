import SwiftUI

@main
struct HelpMacApp: App {
    @StateObject private var monitor = SystemMonitor()
    @StateObject private var notifier = NotificationManager()

    var body: some Scene {
        WindowGroup("helpMac", id: "main") {
            DashboardView()
                .environmentObject(monitor)
                .environmentObject(notifier)
                .frame(minWidth: 920, minHeight: 640)
                .onAppear { monitor.start() }
        }
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(monitor)
        } label: {
            Text(monitor.menuBarTitle)
        }
        .menuBarExtraStyle(.window)
    }
}
