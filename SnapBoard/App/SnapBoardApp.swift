import SwiftUI

@main
struct SnapBoardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("SnapBoard", systemImage: "scissors") {
            MenuBarContent()
                .environmentObject(appDelegate.coordinator)
        }
    }
}
