import AppKit

/// 全屏选区/标注覆盖窗口。每个显示器一个，置顶、透明、可成为 key 以接收键盘。
final class SelectionOverlayWindow: NSWindow {

    init(capture: DisplayCapture,
         windows: [CaptureWindow],
         onCopy: @escaping (NSImage) -> Void,
         onPin: @escaping (NSImage, CGRect) -> Void,
         onOCR: @escaping (CGImage) -> Void,
         onSave: @escaping (NSImage) -> Void,
         onCancel: @escaping () -> Void) {
        let state = CaptureSessionState()
        let canvas = CaptureCanvasView(capture: capture, windows: windows, state: state)
        canvas.onFinish = onCopy
        canvas.onPinImage = onPin
        canvas.onOCRImage = onOCR
        canvas.onSaveImage = onSave
        canvas.onCancel = onCancel

        super.init(contentRect: capture.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)

        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        setFrame(capture.frame, display: true)
        contentView = canvas
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
