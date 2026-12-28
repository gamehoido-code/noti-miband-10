import SwiftUI

@main
struct NotiMiband10App: App {
    @StateObject private var monitor = BandMonitorManager()

    var body: some Scene {
        WindowGroup {
            ContentView(monitor: monitor)
                .onAppear {
                    monitor.handleAppLaunch()
                }
        }
    }
}
