import AppKit
import SwiftUI

/// 串联各模块的中枢：持有共享服务，分发菜单 / 快捷键触发的动作。
/// M1-01 阶段，截图与剪贴板动作仅作占位日志，分别由 M1-02 / M1-04 填充。
@MainActor
final class AppCoordinator: ObservableObject {
    let settings = SettingsStore()
    let permissions = PermissionService()
    private let hotKeys = HotKeyService()
    private let capture = CaptureController()
    private lazy var clipboard = ClipboardController(settings: settings)

    func start() {
        applyDockIconPreference()
        clipboard.start()
        hotKeys.start(bindings: settings.allHotKeyBindings()) { [weak self] action in
            switch action {
            case .capture: self?.triggerCapture()
            case .clipboard: self?.toggleClipboardHistory()
            }
        }
    }

    /// 快捷键改绑结果，供设置页反馈。
    enum HotKeyUpdateResult { case ok, conflict, failed }

    /// 当前动作的快捷键绑定。
    func hotKeyBinding(for action: HotKeyService.Action) -> HotKeyBinding {
        settings.hotKeyBinding(for: action)
    }

    /// 尝试把某动作改绑到新快捷键：先查与其他动作是否冲突，再注册并持久化。
    @discardableResult
    func updateHotKey(_ action: HotKeyService.Action, to binding: HotKeyBinding) -> HotKeyUpdateResult {
        for other in HotKeyService.Action.allCases where other != action {
            if settings.hotKeyBinding(for: other) == binding { return .conflict }
        }
        guard hotKeys.updateBinding(binding, for: action) else { return .failed }
        settings.setHotKeyBinding(binding, for: action)
        return .ok
    }

    /// 恢复某动作的出厂默认快捷键。
    func resetHotKey(_ action: HotKeyService.Action) {
        settings.resetHotKeyBinding(for: action)
        hotKeys.updateBinding(HotKeyService.defaultBindings[action]!, for: action)
    }

    /// 根据设置应用 Dock 图标显隐（G-05）。
    /// 切到 .accessory 时系统会让 App 失活并隐藏窗口，需在切换后重新激活并前置设置窗口，
    /// 否则用户会以为设置面板「闪退」了。
    func applyDockIconPreference() {
        NSApp.setActivationPolicy(settings.showDockIcon ? .regular : .accessory)
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.settingsWindow?.makeKeyAndOrderFront(nil)
        }
    }

    /// 清空剪贴板历史（设置页调用，G-03）。
    func clearClipboardHistory() {
        clipboard.clearHistory()
    }

    func triggerCapture() {
        capture.start()
    }

    func toggleClipboardHistory() {
        clipboard.togglePanel()
    }

    private var settingsWindow: NSWindow?

    func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: SettingsView().environmentObject(self))
        let window = NSWindow(contentViewController: hosting)
        window.title = "SnapBoard 设置"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 460, height: 360))
        window.center()
        window.isReleasedWhenClosed = false
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    func quit() {
        NSApp.terminate(nil)
    }
}
