import AppKit
import CoreGraphics
import UniformTypeIdentifiers

/// 截图流程编排：抓取各显示器画面 → 弹出覆盖窗口 → 选区/标注 → 复制到剪贴板。
@MainActor
final class CaptureController {
    private let captureService = ScreenCaptureService()
    private let pinController = PinController()
    private let ocrService = OCRService()
    private let saveService = ImageSaveService()
    private let settings = SettingsStore()
    private var ocrWindow: OCRResultWindow?
    private var windows: [SelectionOverlayWindow] = []
    private var isActive = false

    func start() {
        guard !isActive else { return }

        // 权限闸门：屏幕录制权限对运行中的进程在启动时即固定，授权后需重启 App 才生效。
        // 未授权时引导用户并停止，避免反复触发系统弹框。
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            showPermissionGuidance()
            return
        }

        isActive = true
        Task {
            let result = await captureService.capture()
            guard !result.displays.isEmpty else {
                NSLog("[SnapBoard] 无可截图画面（请确认已授予屏幕录制权限）")
                isActive = false
                return
            }
            presentOverlays(for: result)
        }
    }

    private func showPermissionGuidance() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = """
        截图功能需要系统的「屏幕录制」权限。

        请按以下步骤操作：
        1. 点击下方「打开系统设置」。
        2. 在「屏幕录制」中打开 SnapBoard 的开关。
        3. 完全退出并重新打开 SnapBoard（授权后必须重启 App 才生效）。
        """
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func presentOverlays(for result: CaptureResult) {
        for capture in result.displays {
            let window = SelectionOverlayWindow(
                capture: capture,
                windows: result.windows,
                onCopy: { [weak self] image in self?.finish(copying: image) },
                onPin: { [weak self] image, frame in self?.finish(pinning: image, at: frame) },
                onOCR: { [weak self] cgImage in self?.finish(ocr: cgImage) },
                onSave: { [weak self] image in self?.finish(saving: image) },
                onCancel: { [weak self] in self?.cancel() })
            windows.append(window)
            window.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
        if let first = windows.first {
            first.makeKey()
            first.makeFirstResponder(first.contentView)
        }
    }

    private func finish(copying image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        teardown()
    }

    private func finish(saving image: NSImage) {
        // 先收起覆盖层，再弹系统保存面板（面板需成为前台 key 窗口）。
        teardown()
        presentSavePanel(for: image)
    }

    /// 弹出系统原生保存面板：标题「保存」、默认文件名、含 Finder 标签栏、位置默认上次目录（首次为下载）。
    private func presentSavePanel(for image: NSImage) {
        let panel = NSSavePanel()
        panel.title = "保存"
        panel.prompt = "保存"
        panel.nameFieldStringValue = defaultFileName()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.showsTagField = true
        panel.directoryURL = settings.initialSaveDirectory

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try saveService.write(image, to: url, tags: panel.tagNames)
            settings.lastSaveDirectoryPath = url.deletingLastPathComponent().path
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            showSaveError(error)
        }
    }

    /// 默认文件名：`screenshot-yyyyMMdd-HHmmss.png`。
    private func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "screenshot-\(formatter.string(from: Date())).png"
    }

    private func showSaveError(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "保存失败"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func finish(pinning image: NSImage, at frame: CGRect) {
        // 先收起覆盖层，再钉图，避免钉图窗口被覆盖层挡住。
        teardown()
        pinController.pin(image: image, at: frame)
    }

    private func finish(ocr cgImage: CGImage) {
        teardown()
        Task { [weak self] in
            guard let self else { return }
            let text = await self.ocrService.recognizeText(in: cgImage)
            if !text.isEmpty {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
            }
            self.showOCRResult(text)
        }
    }

    private func showOCRResult(_ text: String) {
        ocrWindow?.orderOut(nil)
        let window = OCRResultWindow(text: text)
        window.onClose = { [weak self] in self?.ocrWindow = nil }
        ocrWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func cancel() {
        teardown()
    }

    private func teardown() {
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()
        isActive = false
    }
}
