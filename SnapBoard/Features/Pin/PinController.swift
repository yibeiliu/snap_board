import AppKit

/// 钉图窗口管理器：持有所有「钉在桌面」的悬浮窗，支持多个同时存在（O-02）。
@MainActor
final class PinController {
    private var windows: [PinnedWindow] = []

    /// 在指定屏幕位置（全局 AppKit 坐标，y 向上）钉一张图。
    func pin(image: NSImage, at screenFrame: CGRect) {
        let window = PinnedWindow(image: image, screenFrame: screenFrame)
        window.onClose = { [weak self, weak window] in
            self?.windows.removeAll { $0 === window }
        }
        windows.append(window)
        window.orderFrontRegardless()
    }
}
