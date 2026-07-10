import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.start()
        if !coordinator.settings.didCompleteOnboarding {
            showOnboarding()
        }
    }

    private func showOnboarding() {
        let view = OnboardingView { [weak self] in
            self?.coordinator.settings.didCompleteOnboarding = true
            self?.onboardingWindow?.close()
            self?.onboardingWindow = nil
        }
        .environmentObject(coordinator)

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "欢迎使用 SnapBoard"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 460, height: 360))
        window.center()
        window.isReleasedWhenClosed = false
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        onboardingWindow = window
    }
}
