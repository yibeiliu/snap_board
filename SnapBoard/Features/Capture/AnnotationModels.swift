import AppKit
import SwiftUI

/// 标注工具类型（A-01~A-03）。
enum AnnotationTool: String, CaseIterable, Identifiable {
    case pen
    case rectangle
    case ellipse
    case arrow
    case line
    case highlighter
    case mosaic
    case text

    var id: String { rawValue }

    /// 自由绘制类（逐点采集）：画笔、荧光笔。其余为「两点」类（起点+终点）。
    var isFreehand: Bool { self == .pen || self == .highlighter }

    var iconName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .highlighter: return "highlighter"
        case .mosaic: return "square.grid.3x3.fill"
        case .text: return "textformat"
        }
    }

    var label: String {
        switch self {
        case .pen: return "画笔"
        case .rectangle: return "矩形"
        case .ellipse: return "椭圆"
        case .arrow: return "箭头"
        case .line: return "直线"
        case .highlighter: return "高亮"
        case .mosaic: return "马赛克"
        case .text: return "文字"
        }
    }
}

/// 马赛克样式。设计为可扩展枚举：未来新增效果只需在此加 case，UI 与渲染会自动适配。
enum MosaicStyle: String, CaseIterable, Identifiable {
    case pixelate   // 像素块
    case blur       // 毛玻璃（高斯模糊）

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pixelate: return "像素块"
        case .blur: return "毛玻璃"
        }
    }

    var iconName: String {
        switch self {
        case .pixelate: return "square.grid.3x3.fill"
        case .blur: return "drop.fill"
        }
    }
}

/// 单个标注元素：用"数据模型 + 重绘"方式存储，便于撤销/重做与未来的元素编辑（A-08）。
/// 坐标统一采用所属画布视图坐标（点，y 向上）。
struct AnnotationElement: Identifiable {
    let id = UUID()
    var tool: AnnotationTool
    var color: NSColor
    var lineWidth: CGFloat
    /// pen: 多个点；rectangle/ellipse/arrow/line: [起点, 终点]；text: [原点]。
    var points: [CGPoint]
    var text: String = ""
    var fontSize: CGFloat = 18
    /// 文字标注的富文本（支持同一段文字内多种颜色）；为空时回退到 text + color。
    var attributedText: NSAttributedString?
    /// 马赛克样式（仅 tool == .mosaic 有效）。
    var mosaicStyle: MosaicStyle = .pixelate
}

/// 截图会话的共享状态：工具栏与画布共用。
@MainActor
final class CaptureSessionState: ObservableObject {
    /// 当前工具；nil 表示处于选区模式（无标注工具）。
    @Published var currentTool: AnnotationTool? = nil
    @Published var color: Color = .red
    @Published var lineWidth: CGFloat = 4
    @Published var mosaicStyle: MosaicStyle = .pixelate
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasSelection = false

    var onUndo: () -> Void = {}
    var onRedo: () -> Void = {}
    var onCopy: () -> Void = {}
    var onPin: () -> Void = {}
    var onOCR: () -> Void = {}
    var onSave: () -> Void = {}
    var onCancel: () -> Void = {}
}
