import AppKit

/// 后台监听系统剪贴板（C-01）。
/// 在私有串行队列上轮询 `changeCount`，变化时读取内容、去重后回调。**不占用主线程**。
final class PasteboardMonitor {

    /// 捕获到新内容时回调（在监听队列上调用）。
    var onCapture: ((ClipboardItem) -> Void)?
    /// 把图片落地为文件并返回路径（由 ClipboardStore 提供）。
    var imageSaver: ((NSImage) -> String?)?

    private let queue = DispatchQueue(label: "com.snapboard.pasteboardmonitor")
    private let pasteboard = NSPasteboard.general
    private var timer: DispatchSourceTimer?

    private var lastChangeCount: Int = 0
    private var lastSignature: String?
    private var ignoreNextChange = false

    private let interval: TimeInterval = 1.0

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.lastChangeCount = self.pasteboard.changeCount
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + self.interval, repeating: self.interval)
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    /// 取用历史项回写剪贴板时调用：忽略由我们自己引发的下一次变化，避免重复记录。
    func suppressNextChange() {
        queue.async { [weak self] in self?.ignoreNextChange = true }
    }

    private func tick() {
        let current = pasteboard.changeCount
        guard current != lastChangeCount else { return }
        lastChangeCount = current

        if ignoreNextChange {
            ignoreNextChange = false
            // 仍然刷新签名基线，避免随后误判去重。
            lastSignature = pasteboard.string(forType: .string).map { "T:" + $0 }
            return
        }

        // 最优先：复制的是文件（Finder 等），记录为文件类型，取用时可粘贴回文件本身。
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let joined = urls.map { $0.path }.joined(separator: "\n")
            let signature = "F:" + joined
            guard signature != lastSignature else { return }
            lastSignature = signature
            let item = ClipboardItem(id: UUID().uuidString, type: .file, text: joined,
                                     imagePath: nil, createdAt: Date())
            onCapture?(item)
            return
        }

        // 优先文字（富文本本期降级为纯文本，C-02 / 待确认 #6）。
        if let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let signature = "T:" + text
            guard signature != lastSignature else { return } // 连续相同去重
            lastSignature = signature
            let item = ClipboardItem(id: UUID().uuidString, type: .text, text: text,
                                     imagePath: nil, createdAt: Date())
            onCapture?(item)
            return
        }

        // 其次图片。
        if pasteboard.canReadObject(forClasses: [NSImage.self], options: nil),
           let image = NSImage(pasteboard: pasteboard),
           let path = imageSaver?(image) {
            lastSignature = "I:" + path
            let item = ClipboardItem(id: UUID().uuidString, type: .image, text: nil,
                                     imagePath: path, createdAt: Date())
            onCapture?(item)
        }
    }
}
