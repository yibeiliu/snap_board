import AppKit

/// 剪贴板模块编排：监听 → 入库 → 历史面板 → 取用回写。
@MainActor
final class ClipboardController {
    private let store = ClipboardStore()
    private let monitor = PasteboardMonitor()
    private let settings: SettingsStore
    private let viewModel = ClipboardHistoryViewModel()
    private var panel: HistoryPanelWindow?

    init(settings: SettingsStore) {
        self.settings = settings
        viewModel.onUse = { [weak self] item in self?.use(item) }
        viewModel.onClose = { [weak self] in self?.closePanel() }
        viewModel.onDelete = { [weak self] item in self?.delete(item) }
    }

    func start() {
        // 「退出后保留历史」关闭时，启动即清空上次的历史。
        if !settings.clipboardPersist {
            store.clearAll()
        }
        monitor.imageSaver = { [weak self] image in self?.store.saveImageFile(image) }
        monitor.onCapture = { [weak self] item in
            DispatchQueue.main.async { self?.handleCaptured(item) }
        }
        monitor.start()
    }

    private func handleCaptured(_ item: ClipboardItem) {
        // 暂停记录时丢弃（已读到剪贴板，但不入库）。
        guard !settings.clipboardPaused else { return }
        let limit = settings.clipboardHistoryLimit
        store.insert(item)
        store.trim(to: limit)
        viewModel.items = store.fetchRecent(limit: limit)
    }

    /// 清空全部历史（设置页调用）。
    func clearHistory() {
        store.clearAll()
        viewModel.items = []
    }

    /// 删除单条历史（C-07）：删库后刷新列表并修正选中项。
    private func delete(_ item: ClipboardItem) {
        store.delete(id: item.id)
        let limit = settings.clipboardHistoryLimit
        viewModel.items = store.fetchRecent(limit: limit)
        if viewModel.selectedIndex >= viewModel.items.count {
            viewModel.selectedIndex = max(0, viewModel.items.count - 1)
        }
    }

    // MARK: 历史面板（C-05）
    func togglePanel() {
        if panel != nil { closePanel() } else { showPanel() }
    }

    private func showPanel() {
        let limit = settings.clipboardHistoryLimit
        viewModel.items = store.fetchRecent(limit: limit)
        viewModel.selectedIndex = 0

        let window = HistoryPanelWindow(viewModel: viewModel)
        position(window)
        panel = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func closePanel() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// 将面板定位在含鼠标的屏幕中央。
    private func position(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { window.center(); return }
        let size = window.frame.size
        let origin = CGPoint(x: frame.midX - size.width / 2,
                             y: frame.midY - size.height / 2)
        window.setFrameOrigin(origin)
    }

    // MARK: 取用回写（C-09）
    private func use(_ item: ClipboardItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch item.type {
        case .text:
            if let text = item.text { pasteboard.setString(text, forType: .string) }
        case .image:
            if let path = item.imagePath, let image = NSImage(contentsOfFile: path) {
                pasteboard.writeObjects([image])
            }
        case .file:
            let urls = item.filePaths
                .map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            if urls.isEmpty {
                NSLog("[SnapBoard] 文件已不存在，无法取用")
            } else {
                pasteboard.writeObjects(urls as [NSURL])
            }
        }
        monitor.suppressNextChange()
        closePanel()
    }
}
