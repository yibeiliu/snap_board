import AppKit
import SwiftUI
import Combine
import CoreImage

/// 截图核心视图：负责选区（S-01~S-05）、标注绘制（A-01~A-03）、渲染输出。
/// 坐标系：视图坐标（点，y 向上）。每个显示器一个独立实例。
final class CaptureCanvasView: NSView, NSTextViewDelegate {

    // MARK: 输入
    private let capture: DisplayCapture
    private let state: CaptureSessionState
    private let frozenImage: NSImage

    var onFinish: ((NSImage) -> Void)?
    /// 钉图回调：传出渲染后的图像与其在全局屏幕坐标中的 frame。
    var onPinImage: ((NSImage, CGRect) -> Void)?
    /// OCR 回调：传出选区裁剪后的原始 CGImage（不含标注）。
    var onOCRImage: ((CGImage) -> Void)?
    /// 保存回调：传出渲染后的合成图（选区 + 标注）。
    var onSaveImage: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?

    // MARK: 选区与标注状态
    private var selection: CGRect?
    private var elements: [AnnotationElement] = []
    /// 快照式撤销/重做：每次改动（新增/移动）前压入当前 elements 副本，支持任意编辑回退。
    private var undoStack: [[AnnotationElement]] = []
    private var redoStack: [[AnnotationElement]] = []
    /// 拖动文字开始前的 elements 快照，仅在确实发生移动时入栈。
    private var elementsBeforeMove: [AnnotationElement] = []

    // MARK: 智能窗口识别（S-06）
    /// 各窗口在本视图坐标（点，y 向上）中的矩形，前→后顺序。
    private var windowRects: [CGRect] = []
    private var hoveredWindowRect: CGRect?
    private var didDragSinceMouseDown = false

    // MARK: 悬停取色（截图前置态，合并自取色器）
    /// true：处于「尚未开始选区」的悬停取色态（不压暗，显示放大镜 + 颜色面板）。
    private var colorMode = true
    /// 光标是否在本显示器内（多屏：仅所在屏绘制放大镜）。
    private var colorActive = false
    /// 光标在本视图坐标（点，y 向上）。
    private var colorPoint: CGPoint = .zero
    private var sampledColor: NSColor?
    private var colorFormat: ColorFormat = ColorFormat.last
    private var frozenBitmap: NSBitmapImageRep?

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private enum DragMode {
        case none
        case creating
        case moving
        case resizing(Handle)
        case drawing
        case movingElement(Int)
    }

    private var dragMode: DragMode = .none
    private var dragStart: CGPoint = .zero
    private var selectionAtDragStart: CGRect = .zero
    private var currentElement: AnnotationElement?
    /// 拖动元素前其所有顶点，用于整体平移。
    private var movingElementPoints: [CGPoint] = []

    // MARK: 三指拖动（移动元素 / 移动整个选框）
    private enum ThreeFingerTarget {
        case none
        case selection(CGRect)
        case element(Int, [CGPoint])
    }
    private var threeFingerPanning = false
    private var threeFingerTarget: ThreeFingerTarget = .none
    private var threeFingerSnapshot: [AnnotationElement] = []
    private var threeFingerMoved = false
    private var threeFingerStart: CGPoint = .zero   // 起始三指平均归一化坐标

    /// 当前可被抓取/拖动的元素类型：选区模式下文字与马赛克均可；选中某工具时仅同类型可抓取，
    /// 其余绘制类工具优先绘制（高亮不参与拖动）。
    private func grabbableTools() -> Set<AnnotationTool> {
        switch state.currentTool {
        case nil: return [.text, .mosaic]
        case .text: return [.text]
        case .mosaic: return [.mosaic]
        default: return []
        }
    }

    /// 静态 CIContext，供马赛克「毛玻璃」高斯模糊使用。
    private static let ciContext = CIContext(options: nil)

    /// 业界通用的四向移动光标（白底黑描边，深浅背景均可见）。系统无内置 move 光标，故自绘。
    static let moveCursor: NSCursor = {
        let canvasSize = NSSize(width: 24, height: 24)
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        guard let base = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right",
                                 accessibilityDescription: "移动")?
            .withSymbolConfiguration(config) else {
            return NSCursor.openHand
        }
        func tinted(_ color: NSColor) -> NSImage {
            let img = NSImage(size: base.size)
            img.lockFocus()
            base.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
            color.set()
            NSRect(origin: .zero, size: base.size).fill(using: .sourceAtop)
            img.unlockFocus()
            img.isTemplate = false
            return img
        }
        let image = NSImage(size: canvasSize)
        image.lockFocus()
        let rect = NSRect(x: (canvasSize.width - base.size.width) / 2,
                          y: (canvasSize.height - base.size.height) / 2,
                          width: base.size.width, height: base.size.height)
        let outline = tinted(.black)
        for dx in [-1.0, 0.0, 1.0] {
            for dy in [-1.0, 0.0, 1.0] where !(dx == 0 && dy == 0) {
                outline.draw(in: rect.offsetBy(dx: dx, dy: dy))
            }
        }
        tinted(.white).draw(in: rect)
        image.unlockFocus()
        return NSCursor(image: image, hotSpot: NSPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
    }()

    /// 取色精确光标：十字 + 中心小圈（白底黑描边，深浅背景均可见）。
    static let colorCursor: NSCursor = {
        let size = NSSize(width: 26, height: 26)
        let center = NSPoint(x: 13, y: 13)
        let arm: CGFloat = 11
        let gap: CGFloat = 4
        let ring: CGFloat = 3.5
        let img = NSImage(size: size)
        img.lockFocus()
        func drawMark(_ color: NSColor, lineWidth: CGFloat) {
            color.setStroke()
            let p = NSBezierPath()
            p.lineWidth = lineWidth
            p.lineCapStyle = .round
            p.move(to: NSPoint(x: center.x, y: center.y + gap)); p.line(to: NSPoint(x: center.x, y: center.y + arm))
            p.move(to: NSPoint(x: center.x, y: center.y - gap)); p.line(to: NSPoint(x: center.x, y: center.y - arm))
            p.move(to: NSPoint(x: center.x - gap, y: center.y)); p.line(to: NSPoint(x: center.x - arm, y: center.y))
            p.move(to: NSPoint(x: center.x + gap, y: center.y)); p.line(to: NSPoint(x: center.x + arm, y: center.y))
            p.stroke()
            let circle = NSBezierPath(ovalIn: NSRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2))
            circle.lineWidth = lineWidth
            circle.stroke()
        }
        drawMark(NSColor.black.withAlphaComponent(0.85), lineWidth: 3)   // 描边
        drawMark(.white, lineWidth: 1.5)                                  // 核心
        img.unlockFocus()
        return NSCursor(image: img, hotSpot: center)
    }()

    private let handleSize: CGFloat = 8

    // MARK: 工具栏与文字输入
    private var toolbarHost: NSHostingView<AnnotationToolbarView>?
    private var activeTextView: NSTextView?
    private var pendingTextOrigin: CGPoint = .zero
    /// 监听取色板变化，实时更新「正在输入」文字的后续输入颜色（不影响已输入字符）。
    private var colorCancellable: AnyCancellable?
    /// 监听粗细变化，实时调整选中文字 / 后续输入的字号。
    private var lineWidthCancellable: AnyCancellable?
    /// 再次编辑已有文字时：编辑前的 elements 快照（含原文字，供撤销）。nil 表示新建。
    private var pendingEditSnapshot: [AnnotationElement]?
    /// 再次编辑时原文字在 elements 中的下标，提交后插回原位以保持层级顺序。
    private var editingElementIndex: Int?

    // MARK: 初始化
    init(capture: DisplayCapture, windows: [CaptureWindow], state: CaptureSessionState) {
        self.capture = capture
        self.state = state
        self.frozenImage = NSImage(cgImage: capture.image, size: capture.frame.size)
        self.frozenBitmap = NSBitmapImageRep(cgImage: capture.image)
        super.init(frame: CGRect(origin: .zero, size: capture.frame.size))
        wantsLayer = true
        allowedTouchTypes = [.indirect]   // 接收触控板多指触摸（用于三指拖动）

        self.windowRects = Self.convertWindows(windows, displayFrame: capture.frame)

        state.onUndo = { [weak self] in self?.undo() }
        state.onRedo = { [weak self] in self?.redo() }
        state.onCopy = { [weak self] in self?.finishCopy() }
        state.onPin = { [weak self] in self?.finishPin() }
        state.onOCR = { [weak self] in self?.finishOCR() }
        state.onSave = { [weak self] in self?.finishSave() }
        state.onCancel = { [weak self] in self?.onCancel?() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 将窗口的 CG 全局坐标（左上原点、y 向下）转换为本显示器视图的本地坐标（左下原点、y 向上）。
    private static func convertWindows(_ windows: [CaptureWindow], displayFrame: CGRect) -> [CGRect] {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? displayFrame.maxY
        let local = CGRect(origin: .zero, size: displayFrame.size)
        return windows.compactMap { window in
            let cg = window.cgFrame
            let appKitY = primaryMaxY - (cg.origin.y + cg.height)
            let localRect = CGRect(x: cg.origin.x - displayFrame.minX,
                                   y: appKitY - displayFrame.minY,
                                   width: cg.width,
                                   height: cg.height)
            guard localRect.intersects(local) else { return nil }
            return localRect.intersection(local)
        }
    }

    // MARK: 鼠标跟踪（窗口悬停高亮）
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            window?.acceptsMouseMovedEvents = true
            updateTrackingAreas()
            initColorHoverIfNeeded()
        } else {
            NSCursor.arrow.set()
        }
    }

    /// 覆盖层出现时，若光标已在本显示器内，立即进入取色悬停态（无需等首次移动）。
    private func initColorHoverIfNeeded() {
        guard colorMode else { return }
        let global = NSEvent.mouseLocation
        guard capture.frame.contains(global) else { return }
        colorPoint = CGPoint(x: global.x - capture.frame.minX, y: global.y - capture.frame.minY)
        colorActive = true
        sampledColor = sampleColor(at: colorPoint)
        Self.colorCursor.set()
        needsDisplay = true
    }

    // MARK: 取色采样 / 坐标 / 光标
    /// 从冻结截图位图采样某视图点（点，y 向上）对应像素颜色。
    private func sampleColor(at point: CGPoint) -> NSColor? {
        guard let bmp = frozenBitmap else { return nil }
        let px = Int(point.x * capture.scale)
        let py = Int((bounds.height - point.y) * capture.scale)   // 位图原点左上
        guard px >= 0, py >= 0, px < bmp.pixelsWide, py < bmp.pixelsHigh else { return nil }
        return bmp.colorAt(x: px, y: py)?.usingColorSpace(.sRGB)
    }

    /// 视图点 → 全局屏幕坐标（点，左上角为原点）。
    private func globalCoordinate(at point: CGPoint) -> (Int, Int) {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? capture.frame.maxY
        let gx = capture.frame.minX + point.x
        let gyTop = primaryMaxY - (capture.frame.minY + point.y)
        return (Int(gx.rounded()), Int(gyTop.rounded()))
    }

    /// 退出取色悬停态（进入选区/截窗口流程）：恢复默认光标、停止取色绘制。
    private func exitColorMode() {
        colorMode = false
        colorActive = false
        NSCursor.arrow.set()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        // 取色悬停态：仅更新放大镜位置与采样颜色（不显示窗口高亮、不压暗）。
        if colorMode {
            colorPoint = point
            colorActive = true
            sampledColor = sampleColor(at: point)
            Self.colorCursor.set()
            needsDisplay = true
            return
        }

        // 悬停在可拖动元素（文字 / 马赛克）上 → 显示四向移动光标（编辑中不处理）。
        if activeTextView == nil, movableElementIndex(at: point) != nil {
            Self.moveCursor.set()
            if hoveredWindowRect != nil { hoveredWindowRect = nil; needsDisplay = true }
            return
        }
        // 悬停在可整体移动选区的空白处 → 四向移动光标。
        if activeTextView == nil, wouldMoveSelection(at: point) {
            Self.moveCursor.set()
            return
        }
        // 离开上述区域：已有选区时恢复默认箭头。
        if selection != nil { NSCursor.arrow.set() }

        guard selection == nil, state.currentTool == nil else { return }
        let newHover = windowRects.first { $0.contains(point) }
        if newHover != hoveredWindowRect {
            hoveredWindowRect = newHover
            needsDisplay = true
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if colorMode {
            colorPoint = convert(event.locationInWindow, from: nil)
            colorActive = true
            sampledColor = sampleColor(at: colorPoint)
            Self.colorCursor.set()
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        // 取色态：光标移出本屏 → 收起本屏面板并恢复箭头（另一屏会接管）。
        if colorMode {
            colorActive = false
            NSCursor.arrow.set()
            needsDisplay = true
            return
        }
        NSCursor.arrow.set()
        if hoveredWindowRect != nil {
            hoveredWindowRect = nil
            needsDisplay = true
        }
    }

    // MARK: 绘制
    override func draw(_ dirtyRect: NSRect) {
        // 1) 冻结的屏幕画面
        frozenImage.draw(in: bounds)

        // 取色悬停态：不压暗、不高亮窗口，仅在光标所在屏绘制颜色面板（光标为自绘取色十字）。
        if colorMode, selection == nil {
            if colorActive { drawColorPanel(at: colorPoint) }
            return
        }

        // 2) 暗色遮罩
        NSColor.black.withAlphaComponent(0.45).setFill()
        bounds.fill()

        guard let sel = selection else {
            // 未选区时：若悬停在某个窗口上，高亮其边界（S-06）
            if let hover = hoveredWindowRect, state.currentTool == nil {
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: hover).addClip()
                frozenImage.draw(in: bounds)
                NSGraphicsContext.restoreGraphicsState()

                NSColor.controlAccentColor.setStroke()
                let border = NSBezierPath(rect: hover)
                border.lineWidth = 2
                border.stroke()
                drawSizeLabel(for: hover)
            } else {
                drawHint()
            }
            return
        }

        // 3) 选区内还原明亮
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: sel).addClip()
        frozenImage.draw(in: bounds)
        // 标注（裁剪在选区内）
        for element in elements { drawAnnotation(element, translate: .zero) }
        if let current = currentElement { drawAnnotation(current, translate: .zero) }
        NSGraphicsContext.restoreGraphicsState()

        // 4) 选区边框 + 控制点 + 尺寸
        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: sel)
        border.lineWidth = 1
        border.stroke()
        drawHandles(for: sel)
        drawSizeLabel(for: sel)
    }

    private func drawHint() {
        let hint = "拖动框选，或移到窗口上单击截取该窗口，Esc 取消"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.9)
        ]
        let size = hint.size(withAttributes: attrs)
        let point = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        hint.draw(at: point, withAttributes: attrs)
    }

    // MARK: 取色悬停态绘制（矩形颜色面板）
    /// 矩形面板：顶部整条实时颜色，下方色值 + 坐标 + 操作提示。跟随光标右下方，越界翻转。
    private func drawColorPanel(at point: CGPoint) {
        let color = sampledColor ?? .black
        let (gx, gy) = globalCoordinate(at: point)
        let coordText = "X: \(gx)  Y: \(gy)"
        let valueText = colorFormat.string(for: color)
        let hintText = "Tab 切换格式 · ⌘C 复制并关闭"

        let coordFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let hintFont = NSFont.systemFont(ofSize: 10, weight: .regular)
        let white = NSColor.white
        let coordAttrs: [NSAttributedString.Key: Any] = [.font: coordFont, .foregroundColor: white.withAlphaComponent(0.8)]
        let hintAttrs: [NSAttributedString.Key: Any] = [.font: hintFont, .foregroundColor: white.withAlphaComponent(0.55)]

        let pad: CGFloat = 10
        let gap: CGFloat = 5
        let coordSize = coordText.size(withAttributes: coordAttrs)
        let hintSize = hintText.size(withAttributes: hintAttrs)
        // 内容宽固定（以提示文案为基准），面板宽度不随色值格式变化。
        let contentWidth = max(hintSize.width, coordSize.width, 132)

        // 色值字体：默认 14pt，过宽（如 HSL）则缩小字号以适配固定宽度。
        var valueFont = NSFont.monospacedSystemFont(ofSize: 14, weight: .semibold)
        let rawValueWidth = valueText.size(withAttributes: [.font: valueFont]).width
        if rawValueWidth > contentWidth {
            let shrunk = max(9, 14 * contentWidth / rawValueWidth)
            valueFont = NSFont.monospacedSystemFont(ofSize: shrunk, weight: .semibold)
        }
        let valueAttrs: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: white]
        let valueSize = valueText.size(withAttributes: valueAttrs)
        let previewSide = contentWidth   // 顶部放大预览为正方形（宽=内容宽）
        let panelW = contentWidth + pad * 2
        let panelH = pad + previewSide + gap + valueSize.height + gap + coordSize.height + gap + hintSize.height + pad

        // 跟随光标：默认放在右下方，避免遮挡取色点；越界则翻转 / 贴边。
        let offset: CGFloat = 18
        var origin = CGPoint(x: point.x + offset, y: point.y - offset - panelH)
        if origin.x + panelW > bounds.maxX { origin.x = point.x - offset - panelW }
        if origin.x < 0 { origin.x = 4 }
        if origin.y < 0 { origin.y = point.y + offset }
        if origin.y + panelH > bounds.maxY { origin.y = bounds.maxY - panelH - 4 }
        let panel = CGRect(origin: origin, size: CGSize(width: panelW, height: panelH))

        // 背板
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: panel, xRadius: 10, yRadius: 10).fill()

        // 顶部：鼠标周围像素的放大预览（最近邻）+ 网格 + 中心像素高亮。
        let previewRect = CGRect(x: panel.minX + pad, y: panel.maxY - pad - previewSide,
                                 width: previewSide, height: previewSide)
        drawPixelPreview(in: previewRect, at: point, color: color)

        // 下方文字（视图 y 向上：从底部 pad 往上排 提示 / 坐标 / 色值）。
        let hintY = panel.minY + pad
        let coordY = hintY + hintSize.height + gap
        let valueY = coordY + coordSize.height + gap
        hintText.draw(at: CGPoint(x: panel.minX + pad, y: hintY), withAttributes: hintAttrs)
        coordText.draw(at: CGPoint(x: panel.minX + pad, y: coordY), withAttributes: coordAttrs)
        valueText.draw(at: CGPoint(x: panel.minX + pad, y: valueY), withAttributes: valueAttrs)
    }

    /// 在指定矩形内绘制以光标为中心的放大像素预览（最近邻）+ 网格 + 中心像素高亮框 + 十字。
    private func drawPixelPreview(in rect: CGRect, at point: CGPoint, color: NSColor) {
        let s = 13                                 // 采样边长（奇数，保证有正中心像素）
        let sf = CGFloat(s)
        let scale = capture.scale

        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        clip.addClip()

        if let cg = frozenBitmap?.cgImage {
            let cx = point.x * scale
            let cyTop = (bounds.height - point.y) * scale   // 设备像素，原点左上
            var ox = (cx - sf / 2).rounded(.down)
            var oy = (cyTop - sf / 2).rounded(.down)
            ox = max(0, min(ox, CGFloat(cg.width) - sf))
            oy = max(0, min(oy, CGFloat(cg.height) - sf))
            let region = CGRect(x: ox, y: oy, width: sf, height: sf)
            if let crop = cg.cropping(to: region), let ctx = NSGraphicsContext.current {
                ctx.imageInterpolation = .none
                NSImage(cgImage: crop, size: region.size).draw(in: rect)
            }
        } else {
            color.setFill()
            rect.fill()
        }

        // 网格
        let cell = rect.width / sf
        NSColor.white.withAlphaComponent(0.15).setStroke()
        let grid = NSBezierPath()
        grid.lineWidth = 1
        var i: CGFloat = 0
        while i <= sf {
            grid.move(to: CGPoint(x: rect.minX + i * cell, y: rect.minY))
            grid.line(to: CGPoint(x: rect.minX + i * cell, y: rect.maxY))
            grid.move(to: CGPoint(x: rect.minX, y: rect.minY + i * cell))
            grid.line(to: CGPoint(x: rect.maxX, y: rect.minY + i * cell))
            i += 1
        }
        grid.stroke()

        // 中心像素高亮框
        let mid = (sf / 2).rounded(.down)
        let centerCell = CGRect(x: rect.minX + mid * cell, y: rect.minY + mid * cell, width: cell, height: cell)
        NSColor.white.setStroke()
        let box = NSBezierPath(rect: centerCell)
        box.lineWidth = 1.5
        box.stroke()
        NSColor.black.withAlphaComponent(0.5).setStroke()
        let box2 = NSBezierPath(rect: centerCell.insetBy(dx: 1.5, dy: 1.5))
        box2.lineWidth = 1
        box2.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // 外边框
        NSColor.white.withAlphaComponent(0.25).setStroke()
        let border = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        border.lineWidth = 1
        border.stroke()
    }

    private func drawHandles(for rect: CGRect) {
        NSColor.white.setFill()
        NSColor.controlAccentColor.setStroke()
        for (_, point) in handlePoints(for: rect) {
            let r = CGRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2,
                           width: handleSize, height: handleSize)
            let path = NSBezierPath(ovalIn: r)
            path.fill()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawSizeLabel(for rect: CGRect) {
        let wPx = Int(rect.width * capture.scale)
        let hPx = Int(rect.height * capture.scale)
        let text = "\(wPx) × \(hPx)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let textSize = text.size(withAttributes: attrs)
        let padding: CGFloat = 6
        let boxSize = CGSize(width: textSize.width + padding * 2, height: textSize.height + padding)
        var origin = CGPoint(x: rect.minX, y: rect.maxY + 6)
        if origin.y + boxSize.height > bounds.maxY { origin.y = rect.maxY - boxSize.height - 6 }
        let box = CGRect(origin: origin, size: boxSize)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: box.minX + padding, y: box.minY + padding / 2), withAttributes: attrs)
    }

    private func drawAnnotation(_ element: AnnotationElement, translate: CGPoint) {
        let pts = element.points.map { CGPoint(x: $0.x - translate.x, y: $0.y - translate.y) }
        guard !pts.isEmpty else { return }
        element.color.setStroke()
        element.color.setFill()

        switch element.tool {
        case .pen:
            guard pts.count > 1 else { return }
            let path = NSBezierPath()
            path.lineWidth = element.lineWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: pts[0])
            for p in pts.dropFirst() { path.line(to: p) }
            path.stroke()

        case .line:
            guard pts.count >= 2 else { return }
            let path = NSBezierPath()
            path.lineWidth = element.lineWidth
            path.lineCapStyle = .round
            path.move(to: pts[0])
            path.line(to: pts[1])
            path.stroke()

        case .arrow:
            guard pts.count >= 2 else { return }
            drawArrow(from: pts[0], to: pts[1], lineWidth: element.lineWidth)

        case .rectangle:
            guard pts.count >= 2 else { return }
            let path = NSBezierPath(rect: rectFrom(pts[0], pts[1]))
            path.lineWidth = element.lineWidth
            path.stroke()

        case .ellipse:
            guard pts.count >= 2 else { return }
            let path = NSBezierPath(ovalIn: rectFrom(pts[0], pts[1]))
            path.lineWidth = element.lineWidth
            path.stroke()

        case .highlighter:
            guard pts.count > 1 else { return }
            let path = NSBezierPath()
            path.lineWidth = max(12, element.lineWidth * 3)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: pts[0])
            for p in pts.dropFirst() { path.line(to: p) }
            element.color.withAlphaComponent(0.35).setStroke()
            path.stroke()

        case .mosaic:
            guard pts.count >= 2, element.points.count >= 2 else { return }
            let source = rectFrom(element.points[0], element.points[1]) // 原始视图坐标，用于取样
            let dest = rectFrom(pts[0], pts[1])                          // 可能含 translate，用于绘制
            drawMosaic(source: source, dest: dest, style: element.mosaicStyle, strength: element.lineWidth)

        case .text:
            // pts[0] 是文字左上角（点击点）。用与编辑期 NSTextView 相同的 TextKit 布局绘制，保证所见即所得。
            let attributed: NSAttributedString
            if let rich = element.attributedText {
                attributed = rich
            } else {
                attributed = NSAttributedString(string: element.text, attributes: [
                    .font: NSFont.systemFont(ofSize: element.fontSize),
                    .foregroundColor: element.color
                ])
            }
            drawText(attributed, topLeft: pts[0])
        }
    }

    /// 文字内容的实际版式尺寸（与 drawText 相同：lineFragmentPadding=0）。
    private func textSize(_ attributed: NSAttributedString) -> CGSize {
        let storage = NSTextStorage(attributedString: attributed)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 1e7, height: 1e7))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return manager.usedRect(for: container).size
    }

    private func attributedString(for element: AnnotationElement) -> NSAttributedString {
        if let rich = element.attributedText { return rich }
        return NSAttributedString(string: element.text, attributes: [
            .font: NSFont.systemFont(ofSize: element.fontSize),
            .foregroundColor: element.color
        ])
    }

    /// 文字元素在画布坐标中的包围盒（points[0] 为行框顶左角，文本向下延伸）。
    private func textBounds(_ element: AnnotationElement) -> CGRect? {
        guard element.tool == .text, let p = element.points.first else { return nil }
        let size = textSize(attributedString(for: element))
        return CGRect(x: p.x, y: p.y - size.height,
                      width: max(size.width, 8), height: max(size.height, 8))
    }

    /// 可拖动元素的包围盒（文字 / 马赛克）。
    private func elementBounds(_ element: AnnotationElement) -> CGRect? {
        switch element.tool {
        case .text:
            return textBounds(element)
        case .mosaic:
            guard element.points.count >= 2 else { return nil }
            return rectFrom(element.points[0], element.points[1])
        default:
            return nil
        }
    }

    /// 在该点按下是否应「整体移动选区」：
    /// - 无工具：选区内空白处拖动移动（选区外仍为重新框选）；
    /// - 选了工具：选区外的空白（暗色）处拖动移动（选区内留给绘制）。
    /// 控制点（handle）优先用于缩放，故排除。
    private func wouldMoveSelection(at point: CGPoint) -> Bool {
        guard let sel = selection, handleHit(point, sel) == nil else { return false }
        return sel.contains(point) ? (state.currentTool == nil) : (state.currentTool != nil)
    }

    /// 命中测试：返回最上层（最后绘制）、当前可抓取且包含该点的元素下标。命中区域略放大便于抓取。
    private func movableElementIndex(at point: CGPoint) -> Int? {
        let grabbable = grabbableTools()
        guard !grabbable.isEmpty else { return nil }
        for idx in elements.indices.reversed() where grabbable.contains(elements[idx].tool) {
            if let rect = elementBounds(elements[idx]), rect.insetBy(dx: -4, dy: -4).contains(point) {
                return idx
            }
        }
        return nil
    }

    /// 以 topLeft 为文字左上角，用 TextKit 绘制（lineFragmentPadding=0 + 翻转坐标），
    /// 与编辑期 NSTextView 的版式完全一致，确保「光标位置 = 文字落点」。
    private func drawText(_ attributed: NSAttributedString, topLeft: CGPoint) {
        guard !attributed.string.isEmpty,
              let cgCtx = NSGraphicsContext.current?.cgContext else { return }
        let storage = NSTextStorage(attributedString: attributed)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 1e7, height: 1e7))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let glyphRange = manager.glyphRange(for: container)

        cgCtx.saveGState()
        // 切换到以 topLeft 为原点、y 向下的翻转坐标系，复刻 NSTextView 的版式。
        cgCtx.translateBy(x: topLeft.x, y: topLeft.y)
        cgCtx.scaleBy(x: 1, y: -1)
        let flippedCtx = NSGraphicsContext(cgContext: cgCtx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = flippedCtx
        manager.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        cgCtx.restoreGState()
    }

    /// 马赛克：取 source 区域（原始视图坐标）的屏幕像素，按样式处理后绘制到 dest。
    private func drawMosaic(source: CGRect, dest: CGRect, style: MosaicStyle, strength: CGFloat) {
        guard source.width >= 1, source.height >= 1 else { return }
        let scale = capture.scale
        let pixelRect = CGRect(x: source.minX * scale,
                               y: (bounds.height - source.maxY) * scale,
                               width: source.width * scale,
                               height: source.height * scale)
        guard let crop = capture.image.cropping(to: pixelRect) else { return }

        let processed: CGImage?
        let interpolation: NSImageInterpolation
        switch style {
        case .pixelate:
            processed = pixelatedImage(crop, source: source, blockSize: max(6, strength * 2))
            interpolation = .none // 最近邻放大 → 块状
        case .blur:
            processed = blurredImage(crop, radius: max(2, strength) * scale)
            interpolation = .high
        }
        guard let result = processed else { return }

        let image = NSImage(cgImage: result, size: dest.size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = interpolation
        image.draw(in: dest)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// 像素块：降采样为 cols×rows 小图（绘制时用最近邻放大成块）。
    private func pixelatedImage(_ crop: CGImage, source: CGRect, blockSize: CGFloat) -> CGImage? {
        let cols = max(1, Int(source.width / blockSize))
        let rows = max(1, Int(source.height / blockSize))
        guard let small = CGContext(data: nil, width: cols, height: rows,
                                    bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: cols, height: rows))
        return small.makeImage()
    }

    /// 毛玻璃：高斯模糊（先 clamp 边缘避免透明描边，再裁回原范围）。
    private func blurredImage(_ crop: CGImage, radius: CGFloat) -> CGImage? {
        let ci = CIImage(cgImage: crop)
        let clamped = ci.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur",
                                    parameters: [kCIInputImageKey: clamped,
                                                 kCIInputRadiusKey: radius]) else { return nil }
        guard let output = filter.outputImage else { return nil }
        return Self.ciContext.createCGImage(output, from: ci.extent)
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) {
        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.move(to: start)
        path.line(to: end)

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = max(12, lineWidth * 3)
        let headAngle = CGFloat.pi / 6
        let p1 = CGPoint(x: end.x - headLength * cos(angle - headAngle),
                         y: end.y - headLength * sin(angle - headAngle))
        let p2 = CGPoint(x: end.x - headLength * cos(angle + headAngle),
                         y: end.y - headLength * sin(angle + headAngle))
        path.move(to: end); path.line(to: p1)
        path.move(to: end); path.line(to: p2)
        path.stroke()
    }

    // MARK: 几何辅助
    private func rectFrom(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private func handlePoints(for rect: CGRect) -> [(Handle, CGPoint)] {
        [
            (.topLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.top, CGPoint(x: rect.midX, y: rect.maxY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY))
        ]
    }

    private func handleHit(_ point: CGPoint, _ rect: CGRect) -> Handle? {
        for (handle, p) in handlePoints(for: rect) {
            let r = CGRect(x: p.x - handleSize, y: p.y - handleSize,
                           width: handleSize * 2, height: handleSize * 2)
            if r.contains(point) { return handle }
        }
        return nil
    }

    // MARK: 鼠标事件
    override func mouseDown(with event: NSEvent) {
        // 三指拖动进行中（系统「三指拖移」会合成鼠标事件）→ 交给触摸独占，忽略鼠标，避免两套逻辑抢着移动产生闪烁。
        if threeFingerPanning { return }
        finishTextEditingIfNeeded()
        let point = convert(event.locationInWindow, from: nil)
        didDragSinceMouseDown = false

        // 双击已提交文字 → 再次进入编辑。
        if event.clickCount == 2, let idx = movableElementIndex(at: point), elements[idx].tool == .text {
            beginEditingExisting(idx)
            return
        }

        // 抓取已提交文字 / 马赛克进行拖动（优先于新建标注 / 选区移动）。
        if let idx = movableElementIndex(at: point) {
            dragMode = .movingElement(idx)
            dragStart = point
            movingElementPoints = elements[idx].points
            elementsBeforeMove = elements
            Self.moveCursor.set()
            hideToolbar()
            return
        }

        if let tool = state.currentTool, let sel = selection, sel.contains(point) {
            if tool == .text {
                beginTextEditing(at: point)
                return
            }
            dragMode = .drawing
            let initialPoints: [CGPoint] = tool.isFreehand ? [point] : [point, point]
            var element = AnnotationElement(tool: tool,
                                            color: NSColor(state.color),
                                            lineWidth: state.lineWidth,
                                            points: initialPoints)
            element.mosaicStyle = state.mosaicStyle
            currentElement = element
            hideToolbar()
            return
        }

        // 选区模式
        if let sel = selection, let handle = handleHit(point, sel) {
            dragMode = .resizing(handle)
            dragStart = point
            selectionAtDragStart = sel
        } else if wouldMoveSelection(at: point), let sel = selection {
            // 空白处拖动 → 整体移动选区（无工具时选区内 / 选了工具时选区外）
            dragMode = .moving
            dragStart = point
            selectionAtDragStart = sel
        } else {
            // 尚无选区或选区外重新框选：记录起点，待 mouseUp 判定是"单击窗口"还是"拖拽框选"
            dragMode = .creating
            dragStart = point
        }
        hideToolbar()
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if threeFingerPanning { return }
        let point = convert(event.locationInWindow, from: nil)
        if abs(point.x - dragStart.x) > 3 || abs(point.y - dragStart.y) > 3 {
            didDragSinceMouseDown = true
        }
        switch dragMode {
        case .creating:
            // 未过阈值不建选区，避免手抖直接退出取色态。
            guard didDragSinceMouseDown else { break }
            if colorMode { exitColorMode() }   // 开始框选 → 退出取色，进入压暗选区
            selection = rectFrom(dragStart, point)
            hoveredWindowRect = nil
        case .moving:
            var rect = selectionAtDragStart
            rect.origin.x += point.x - dragStart.x
            rect.origin.y += point.y - dragStart.y
            selection = clampToBounds(rect)
        case .resizing(let handle):
            selection = resize(selectionAtDragStart, handle: handle, to: point)
        case .drawing:
            updateDrawing(to: point)
        case .movingElement(let idx):
            guard elements.indices.contains(idx) else { break }
            let dx = point.x - dragStart.x, dy = point.y - dragStart.y
            elements[idx].points = movingElementPoints.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        case .none:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if threeFingerPanning { return }
        switch dragMode {
        case .drawing:
            if var element = currentElement {
                if element.tool.isFreehand, element.points.count < 2 {
                    element.points.append(CGPoint(x: element.points[0].x + 0.1,
                                                  y: element.points[0].y))
                }
                pushUndoSnapshot()
                elements.append(element)
            }
            currentElement = nil
        case .creating:
            if !didDragSinceMouseDown {
                // 单击（无拖动）：命中最近窗口则截取该窗口，否则保持取色悬停态。
                let point = convert(event.locationInWindow, from: nil)
                if let clicked = windowRects.first(where: { $0.contains(point) }) {
                    exitColorMode()
                    selection = clicked
                }
            } else if let sel = selection, sel.width < 4 || sel.height < 4 {
                selection = nil
            }
            hoveredWindowRect = nil
        case .movingElement:
            if didDragSinceMouseDown {
                undoStack.append(elementsBeforeMove)
                redoStack.removeAll()
            }
            Self.moveCursor.set()
        default:
            break
        }
        dragMode = .none
        // 未产生选区（空白单击 / 过小框选）→ 回到取色悬停态。
        if selection == nil {
            colorMode = true
            initColorHoverIfNeeded()
        }
        refreshState()
        updateToolbar()
        needsDisplay = true
    }

    private func updateDrawing(to point: CGPoint) {
        guard var element = currentElement else { return }
        if element.tool.isFreehand {
            element.points.append(point)
        } else {
            element.points[1] = point
        }
        currentElement = element
    }

    private func clampToBounds(_ rect: CGRect) -> CGRect {
        var r = rect
        r.origin.x = max(0, min(r.origin.x, bounds.width - r.width))
        r.origin.y = max(0, min(r.origin.y, bounds.height - r.height))
        return r
    }

    private func resize(_ rect: CGRect, handle: Handle, to point: CGPoint) -> CGRect {
        var minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
        switch handle {
        case .topLeft: minX = point.x; maxY = point.y
        case .top: maxY = point.y
        case .topRight: maxX = point.x; maxY = point.y
        case .right: maxX = point.x
        case .bottomRight: maxX = point.x; minY = point.y
        case .bottom: minY = point.y
        case .bottomLeft: minX = point.x; minY = point.y
        case .left: minX = point.x
        }
        return CGRect(x: min(minX, maxX), y: min(minY, maxY),
                      width: abs(maxX - minX), height: abs(maxY - minY))
    }

    // MARK: 三指拖动（触控板）—— 在元素上移动该元素，在空白处移动整个选框
    /// 任意标注元素的包围盒（不限工具），用于三指拖动命中测试。
    private func anyElementBounds(_ element: AnnotationElement) -> CGRect? {
        switch element.tool {
        case .text:
            return textBounds(element)
        case .mosaic:
            guard element.points.count >= 2 else { return nil }
            return rectFrom(element.points[0], element.points[1])
        default:
            guard let first = element.points.first else { return nil }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in element.points {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let pad = max(6, element.lineWidth)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .insetBy(dx: -pad, dy: -pad)
        }
    }

    /// 命中最上层、包含该点的任意元素。
    private func anyElementIndex(at point: CGPoint) -> Int? {
        for idx in elements.indices.reversed() {
            if let rect = anyElementBounds(elements[idx]), rect.contains(point) { return idx }
        }
        return nil
    }

    private func averageNormalized(_ touches: Set<NSTouch>) -> CGPoint {
        guard !touches.isEmpty else { return .zero }
        var sx: CGFloat = 0, sy: CGFloat = 0
        for t in touches { sx += t.normalizedPosition.x; sy += t.normalizedPosition.y }
        let n = CGFloat(touches.count)
        return CGPoint(x: sx / n, y: sy / n)
    }

    override func touchesBegan(with event: NSEvent) {
        let touching = event.touches(matching: .touching, in: self)
        if touching.count == 3, !threeFingerPanning, activeTextView == nil, let sel = selection {
            finishTextEditingIfNeeded()
            // 取消可能由合成鼠标事件设置的拖拽状态，避免与触摸冲突。
            dragMode = .none
            currentElement = nil
            threeFingerPanning = true
            threeFingerMoved = false
            threeFingerStart = averageNormalized(touching)
            let mouse = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
            if let idx = anyElementIndex(at: mouse) {
                threeFingerTarget = .element(idx, elements[idx].points)
                threeFingerSnapshot = elements
            } else {
                threeFingerTarget = .selection(sel)
            }
            hideToolbar()
        } else {
            super.touchesBegan(with: event)
        }
    }

    override func touchesMoved(with event: NSEvent) {
        guard threeFingerPanning else { super.touchesMoved(with: event); return }
        let touching = event.touches(matching: .touching, in: self)
        // 仅在「恰好 3 指」时更新；少于 3 指（开始松手）则冻结，避免剩余触点质心突变导致抖动。
        guard touching.count == 3 else { return }
        let avg = averageNormalized(touching)
        let gain: CGFloat = 1.5   // 满触控板位移 ≈ gain × 整屏
        let dx = (avg.x - threeFingerStart.x) * bounds.width * gain
        let dy = (avg.y - threeFingerStart.y) * bounds.height * gain
        if abs(dx) > 0.5 || abs(dy) > 0.5 { threeFingerMoved = true }
        switch threeFingerTarget {
        case .selection(let rect):
            selection = clampToBounds(rect.offsetBy(dx: dx, dy: dy))
        case .element(let idx, let pts):
            guard elements.indices.contains(idx) else { break }
            elements[idx].points = pts.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        case .none:
            break
        }
        needsDisplay = true
    }

    override func touchesEnded(with event: NSEvent) {
        guard threeFingerPanning else { super.touchesEnded(with: event); return }
        let touching = event.touches(matching: .touching, in: self)
        if touching.isEmpty { endThreeFingerPan() }
    }

    override func touchesCancelled(with event: NSEvent) {
        if threeFingerPanning { endThreeFingerPan() } else { super.touchesCancelled(with: event) }
    }

    private func endThreeFingerPan() {
        if threeFingerMoved, case .element = threeFingerTarget {
            undoStack.append(threeFingerSnapshot)
            redoStack.removeAll()
        }
        threeFingerPanning = false
        threeFingerMoved = false
        threeFingerTarget = .none
        threeFingerSnapshot = []
        refreshState()
        updateToolbar()
        needsDisplay = true
    }

    // MARK: 键盘
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            NSCursor.arrow.set()
            onCancel?()
        case 48 where colorMode: // Tab：切换取色格式
            let all = ColorFormat.allCases
            let cur = all.firstIndex(of: colorFormat) ?? 0
            colorFormat = all[(cur + 1) % all.count]
            ColorFormat.last = colorFormat
            needsDisplay = true
        case 123 where colorMode: nudgeColorCursor(dx: -1, dy: 0)  // ←
        case 124 where colorMode: nudgeColorCursor(dx: 1, dy: 0)   // →
        case 125 where colorMode: nudgeColorCursor(dx: 0, dy: 1)   // ↓（左上原点，y 向下增）
        case 126 where colorMode: nudgeColorCursor(dx: 0, dy: -1)  // ↑
        case 36, 76 where !colorMode: // Return / Enter：复制选区（取色态不响应）
            finishCopy()
        default:
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // 取色悬停态：⌘C 复制颜色并关闭覆盖层。
        if colorMode, event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "c" {
            copyColorAndClose()
            return true
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            if event.modifierFlags.contains(.shift) { redo() } else { undo() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// 方向键微调取色点：以整点步进移动系统光标（Retina 会取整为整点，避免上/左跳 2 像素、下/右无反应），
    /// 并同步刷新取色点、采样颜色与面板。dx/dy 为左上原点约定（右 +x、下 +y），单位「点」。
    private func nudgeColorCursor(dx: CGFloat, dy: CGFloat) {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? capture.frame.maxY
        let mouse = NSEvent.mouseLocation                 // AppKit 全局（左下原点，点）
        let newXTop = (mouse.x + dx).rounded()
        let newYTop = (primaryMaxY - mouse.y + dy).rounded()
        CGWarpMouseCursorPosition(CGPoint(x: newXTop, y: newYTop))
        CGAssociateMouseAndMouseCursorPosition(1)         // warp 后立即恢复关联，避免光标粘滞

        // 换算回本视图坐标（左下原点，点）。
        let gxAppKit = newXTop
        let gyAppKit = primaryMaxY - newYTop
        let local = CGPoint(x: gxAppKit - capture.frame.minX, y: gyAppKit - capture.frame.minY)
        guard bounds.contains(local) else { return }      // 移出本屏则不更新（避免坐标错乱）
        colorPoint = local
        colorActive = true
        sampledColor = sampleColor(at: local)
        Self.colorCursor.set()
        needsDisplay = true
    }

    /// 复制当前取样颜色到剪贴板并关闭覆盖层。
    private func copyColorAndClose() {
        let color = sampledColor ?? sampleColor(at: colorPoint) ?? .black
        let str = colorFormat.string(for: color)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(str, forType: .string)
        ColorFormat.last = colorFormat
        NSCursor.arrow.set()
        onCancel?()
    }

    // MARK: 撤销 / 重做（A-06，快照式）
    /// 在改动 elements 之前调用，记录可回退点。
    private func pushUndoSnapshot() {
        undoStack.append(elements)
        redoStack.removeAll()
    }

    private func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(elements)
        elements = prev
        refreshState()
        needsDisplay = true
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(elements)
        elements = next
        refreshState()
        needsDisplay = true
    }

    private func refreshState() {
        state.canUndo = !undoStack.isEmpty
        state.canRedo = !redoStack.isEmpty
        state.hasSelection = selection != nil
    }

    // MARK: 文字输入（A-03，富文本：可在输入过程中切换颜色）
    /// 新建文字。pendingTextOrigin = 文本「行框顶」锚点；点击点对应字形顶部（而非行框顶），
    /// 因此把行框顶上移一个「行框顶→字形顶」的间隙，使可见文字正好落在点击/光标处。
    private func beginTextEditing(at point: CGPoint) {
        finishTextEditingIfNeeded()
        let fontSize = max(14, state.lineWidth * 4)
        let font = NSFont.systemFont(ofSize: fontSize)
        let topGap = max(0, font.ascender - font.capHeight)
        pendingTextOrigin = CGPoint(x: point.x, y: point.y + topGap)
        pendingEditSnapshot = nil
        editingElementIndex = nil
        installTextEditor(font: font, initial: nil)
    }

    /// 双击再次编辑已有文字：从画布移除原元素（避免重影），载入其富文本继续编辑，提交时插回原位。
    private func beginEditingExisting(_ idx: Int) {
        finishTextEditingIfNeeded()
        guard elements.indices.contains(idx), elements[idx].tool == .text else { return }
        let element = elements[idx]
        let initial = element.attributedText
        let font: NSFont
        if let initial, initial.length > 0,
           let f = initial.attribute(.font, at: 0, effectiveRange: nil) as? NSFont {
            font = f
        } else {
            font = .systemFont(ofSize: element.fontSize)
        }
        pendingEditSnapshot = elements
        editingElementIndex = idx
        pendingTextOrigin = element.points.first ?? .zero
        elements.remove(at: idx)
        needsDisplay = true
        installTextEditor(font: font, initial: initial)
    }

    /// 在 pendingTextOrigin 处创建文字输入框；initial 非空时载入已有富文本（再次编辑）。
    private func installTextEditor(font: NSFont, initial: NSAttributedString?) {
        let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
        // 无底色、无内边距，文字框紧贴文字；初始为单行高度，输入时自适应宽高。
        let textView = AnnotationTextView(frame: CGRect(x: pendingTextOrigin.x,
                                                        y: pendingTextOrigin.y - lineHeight,
                                                        width: 8, height: lineHeight))
        textView.onCommit = { [weak self] in self?.finishTextEditingIfNeeded() }
        textView.isRichText = true
        textView.drawsBackground = false
        textView.insertionPointColor = NSColor(state.color)
        textView.font = font
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false
        let bigValue = CGFloat.greatestFiniteMagnitude
        textView.textContainer?.size = CGSize(width: bigValue, height: bigValue)
        textView.maxSize = CGSize(width: bigValue, height: bigValue)
        textView.typingAttributes = [.font: font, .foregroundColor: NSColor(state.color)]
        textView.delegate = self
        if let initial, initial.length > 0 {
            textView.textStorage?.setAttributedString(initial)
            textView.setSelectedRange(NSRange(location: initial.length, length: 0))
        }
        addSubview(textView)
        window?.makeFirstResponder(textView)
        activeTextView = textView
        if initial != nil { resizeTextView(textView) }

        // 实时跟随取色板：有选区时给选中文字改色；否则仅改变后续输入颜色（已输入字符保持原色）。
        colorCancellable = state.$color
            .receive(on: RunLoop.main)
            .sink { [weak self] newColor in
                guard let self, let tv = self.activeTextView else { return }
                let ns = NSColor(newColor)
                let selected = tv.selectedRange()
                if selected.length > 0 {
                    tv.textStorage?.addAttribute(.foregroundColor, value: ns, range: selected)
                }
                tv.typingAttributes[.foregroundColor] = ns
                tv.insertionPointColor = ns
                // 选色通常经弹层操作，会让文本框失焦；选完恢复焦点（并保留原选区）以便继续编辑。
                DispatchQueue.main.async {
                    self.window?.makeFirstResponder(tv)
                    if selected.length > 0 { tv.setSelectedRange(selected) }
                }
            }

        // 实时跟随粗细：有选区时改选中文字字号；否则只影响后续输入。滑条为连续拖动，不抢焦点。
        lineWidthCancellable = state.$lineWidth
            .receive(on: RunLoop.main)
            .sink { [weak self] newWidth in
                guard let self, let tv = self.activeTextView else { return }
                let newFont = NSFont.systemFont(ofSize: max(14, newWidth * 4))
                let selected = tv.selectedRange()
                if selected.length > 0 {
                    tv.textStorage?.addAttribute(.font, value: newFont, range: selected)
                }
                tv.typingAttributes[.font] = newFont
                self.resizeTextView(tv)
            }
    }

    /// 输入过程中根据内容自适应文字框宽高，并保持左上角锚定在点击点。
    private func resizeTextView(_ tv: NSTextView) {
        guard let lm = tv.layoutManager, let container = tv.textContainer else { return }
        lm.ensureLayout(for: container)
        let used = lm.usedRect(for: container)
        let font = tv.font ?? .systemFont(ofSize: 18)
        let minHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
        let width = max(8, ceil(used.width) + 3) // +3 给光标留位置
        let height = max(minHeight, ceil(used.height))
        tv.frame = CGRect(x: pendingTextOrigin.x, y: pendingTextOrigin.y - height,
                          width: width, height: height)
    }

    func textDidChange(_ notification: Notification) {
        if let tv = activeTextView { resizeTextView(tv) }
    }

    private func finishTextEditingIfNeeded() {
        guard let textView = activeTextView else { return }
        let attributed = textView.attributedString()
        colorCancellable?.cancel()
        colorCancellable = nil
        lineWidthCancellable?.cancel()
        lineWidthCancellable = nil
        textView.removeFromSuperview()
        activeTextView = nil
        window?.makeFirstResponder(self)

        let editSnapshot = pendingEditSnapshot   // 非空 = 再次编辑已有文字
        let insertIndex = editingElementIndex
        pendingEditSnapshot = nil
        editingElementIndex = nil

        let isEmpty = attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            // 新建为空：忽略；再次编辑被清空：等同删除该文字（可撤销）。
            if let editSnapshot {
                undoStack.append(editSnapshot)
                redoStack.removeAll()
                refreshState()
                needsDisplay = true
            }
            return
        }

        var element = AnnotationElement(tool: .text,
                                        color: NSColor(state.color),
                                        lineWidth: state.lineWidth,
                                        points: [pendingTextOrigin])
        element.attributedText = attributed

        if let editSnapshot {
            undoStack.append(editSnapshot)   // 撤销可回到「编辑前」的原文字
            redoStack.removeAll()
        } else {
            pushUndoSnapshot()
        }

        if let insertIndex, insertIndex <= elements.count {
            elements.insert(element, at: insertIndex)
        } else {
            elements.append(element)
        }
        refreshState()
        needsDisplay = true
    }
    // MARK: 工具栏
    private func updateToolbar() {
        guard let sel = selection, sel.width > 8, sel.height > 8 else { hideToolbar(); return }
        let host: NSHostingView<AnnotationToolbarView>
        if let existing = toolbarHost {
            host = existing
        } else {
            host = NSHostingView(rootView: AnnotationToolbarView(state: state))
            host.translatesAutoresizingMaskIntoConstraints = true
            addSubview(host)
            toolbarHost = host
        }
        let size = host.fittingSize
        let margin: CGFloat = 8
        var origin = CGPoint(x: sel.minX, y: sel.minY - size.height - margin)   // 选区下方（外侧）
        if origin.y < 0 {
            let above = sel.maxY + margin                                        // 选区上方（外侧）
            if above + size.height <= bounds.maxY {
                origin.y = above
            } else {
                origin.y = sel.minY + margin                                     // 上下外侧都放不下（如全屏）→ 选区内部底边
            }
        }
        origin.x = max(0, min(origin.x, bounds.width - size.width))
        // 兜底：确保工具栏完整落在屏幕内
        origin.y = max(0, min(origin.y, bounds.height - size.height))
        host.frame = CGRect(origin: origin, size: size)
        host.isHidden = false
    }

    private func hideToolbar() {
        toolbarHost?.isHidden = true
    }

    // MARK: 输出（O-01）
    private func finishCopy() {
        finishTextEditingIfNeeded()
        guard let sel = selection, sel.width > 1, sel.height > 1 else {
            onCancel?()
            return
        }
        guard let image = renderOutput(for: sel) else {
            onCancel?()
            return
        }
        onFinish?(image)
    }

    /// 钉在桌面（O-02）：渲染选区并把它在屏幕上的全局 frame 一并传出。
    private func finishPin() {
        finishTextEditingIfNeeded()
        guard let sel = selection, sel.width > 1, sel.height > 1,
              let image = renderOutput(for: sel) else {
            onCancel?()
            return
        }
        // 视图本地坐标 → 全局 AppKit 坐标（本显示器 frame 原点 + 选区原点）。
        let globalFrame = CGRect(x: capture.frame.minX + sel.minX,
                                 y: capture.frame.minY + sel.minY,
                                 width: sel.width,
                                 height: sel.height)
        onPinImage?(image, globalFrame)
    }

    /// 保存为文件（O-03）：渲染选区 + 标注为合成图并传出。
    private func finishSave() {
        finishTextEditingIfNeeded()
        guard let sel = selection, sel.width > 1, sel.height > 1,
              let image = renderOutput(for: sel) else {
            onCancel?()
            return
        }
        onSaveImage?(image)
    }

    /// OCR（O-04）：裁出选区原始像素（不含标注）传出识别。
    private func finishOCR() {
        finishTextEditingIfNeeded()
        guard let sel = selection, sel.width > 1, sel.height > 1,
              let cgImage = croppedCGImage(for: sel) else {
            onCancel?()
            return
        }
        onOCRImage?(cgImage)
    }

    /// 选区对应的全分辨率原始裁剪图（不含标注），供 OCR 使用。
    private func croppedCGImage(for sel: CGRect) -> CGImage? {
        let scale = capture.scale
        let pixelRect = CGRect(x: sel.minX * scale,
                               y: (bounds.height - sel.maxY) * scale,
                               width: sel.width * scale,
                               height: sel.height * scale)
        return capture.image.cropping(to: pixelRect)
    }

    /// 渲染选区 + 标注为全分辨率图像。
    private func renderOutput(for sel: CGRect) -> NSImage? {
        let scale = capture.scale
        let pixelRect = CGRect(x: sel.minX * scale,
                               y: (bounds.height - sel.maxY) * scale,
                               width: sel.width * scale,
                               height: sel.height * scale)
        guard let cropped = capture.image.cropping(to: pixelRect) else { return nil }

        let pixelWidth = Int(sel.width * scale)
        let pixelHeight = Int(sel.height * scale)
        guard pixelWidth > 0, pixelHeight > 0,
              let ctx = CGContext(data: nil,
                                  width: pixelWidth,
                                  height: pixelHeight,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        ctx.draw(cropped, in: CGRect(origin: .zero, size: sel.size))

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        for element in elements { drawAnnotation(element, translate: sel.origin) }
        NSGraphicsContext.restoreGraphicsState()

        guard let outputCG = ctx.makeImage() else { return nil }
        return NSImage(cgImage: outputCG, size: sel.size)
    }
}

/// 截图标注文字输入框：
/// - Enter / Esc：提交并结束当前文字输入；
/// - Shift / Option / Command + Enter：插入换行。
/// 在 keyDown 直接处理，避免首次成为第一响应者时 doCommandBy 吞掉首个按键。
private final class AnnotationTextView: NSTextView {
    var onCommit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: // Return / 小键盘 Enter
            let newlineModifiers: NSEvent.ModifierFlags = [.shift, .option, .command]
            if !event.modifierFlags.intersection(newlineModifiers).isEmpty {
                insertNewline(self)
            } else {
                onCommit?()
            }
        case 53: // Esc
            onCommit?()
        default:
            super.keyDown(with: event)
        }
    }
}
