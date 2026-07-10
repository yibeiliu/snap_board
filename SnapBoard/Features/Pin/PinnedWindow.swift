import AppKit
import UniformTypeIdentifiers

/// 钉在桌面的置顶悬浮窗（O-02）。
/// 显示一张截图，置顶但不抢全局焦点，可拖动、缩放、调透明度、右键操作。
final class PinnedWindow: NSWindow {

    /// 关闭时回调，供 PinController 释放强引用。
    var onClose: (() -> Void)?

    init(image: NSImage, screenFrame: CGRect) {
        // 初始尺寸至少给个可见下限，避免选区过小时窗口不可操作。
        var frame = screenFrame
        if frame.width < 40 || frame.height < 40 {
            frame.size = CGSize(width: max(frame.width, 120), height: max(frame.height, 90))
        }

        super.init(contentRect: frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false // 由内容视图自行处理拖动
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinnedImageView(image: image)
        view.onRequestClose = { [weak self] in self?.closePin() }
        contentView = view
        setFrame(frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func closePin() {
        onClose?()
        orderOut(nil)
        close()
    }
}

/// 钉图内容视图：绘制图像，处理拖动、滚轮/捏合缩放、右键菜单。
final class PinnedImageView: NSView, NSMenuDelegate {

    private let image: NSImage
    var onRequestClose: (() -> Void)?
    private weak var opacitySlider: NSSlider?

    init(image: NSImage) {
        self.image = image
        super.init(frame: CGRect(origin: .zero, size: image.size))
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.6).cgColor
        menu = buildMenu()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds,
                   from: .zero,
                   operation: .copy,
                   fraction: 1.0,
                   respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    // MARK: 拖动（点按任意位置移动窗口）
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    // MARK: 缩放（保持纵横比，围绕中心）
    override func scrollWheel(with event: NSEvent) {
        let factor = 1 + event.scrollingDeltaY / 400
        scaleWindow(by: factor)
    }

    override func magnify(with event: NSEvent) {
        scaleWindow(by: 1 + event.magnification)
    }

    private func scaleWindow(by factor: CGFloat) {
        guard factor.isFinite, factor > 0, let window else { return }
        let old = window.frame
        let center = CGPoint(x: old.midX, y: old.midY)
        let aspect = old.height / max(old.width, 1)
        var newW = old.width * factor
        newW = max(60, min(newW, 6000))
        let newH = newW * aspect
        let newFrame = CGRect(x: center.x - newW / 2,
                              y: center.y - newH / 2,
                              width: newW,
                              height: newH)
        window.setFrame(newFrame, display: true)
    }

    // MARK: 键盘（Esc / Cmd+W 关闭）
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onRequestClose?() } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            onRequestClose?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: 右键菜单
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "复制", action: #selector(copyImage), keyEquivalent: "")
        menu.addItem(withTitle: "保存为图片…", action: #selector(saveImage), keyEquivalent: "")

        menu.addItem(.separator())
        let opacityItem = NSMenuItem()
        opacityItem.view = makeOpacitySliderView()
        menu.addItem(opacityItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: "关闭", action: #selector(closeFromMenu), keyEquivalent: "")

        for item in menu.items where item.action != nil { item.target = self }
        return menu
    }

    /// 菜单内嵌的透明度无极调节滑块。
    private func makeOpacitySliderView() -> NSView {
        let container = NSView(frame: CGRect(x: 0, y: 0, width: 220, height: 36))

        let label = NSTextField(labelWithString: "透明度")
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.frame = CGRect(x: 14, y: 9, width: 48, height: 18)

        let slider = NSSlider(value: Double(window?.alphaValue ?? 1.0),
                              minValue: 0.2, maxValue: 1.0,
                              target: self, action: #selector(opacityChanged(_:)))
        slider.isContinuous = true
        slider.frame = CGRect(x: 64, y: 7, width: 140, height: 20)

        container.addSubview(label)
        container.addSubview(slider)
        opacitySlider = slider
        return container
    }

    @objc private func opacityChanged(_ sender: NSSlider) {
        window?.alphaValue = CGFloat(sender.doubleValue)
    }

    // 每次打开菜单时，滑块同步当前透明度。
    func menuWillOpen(_ menu: NSMenu) {
        if let alpha = window?.alphaValue {
            opacitySlider?.doubleValue = Double(alpha)
        }
    }

    @objc private func copyImage() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
    }

    @objc private func saveImage() {
        guard let data = pngData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "SnapBoard-\(formatter.string(from: Date())).png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? data.write(to: url)
        }
    }

    @objc private func closeFromMenu() {
        onRequestClose?()
    }

    private func pngData() -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
