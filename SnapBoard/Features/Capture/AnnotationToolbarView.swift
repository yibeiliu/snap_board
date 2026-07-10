import SwiftUI

/// 选区确认后浮现的标注工具栏（A-01~A-07、O-01、O-02、O-04）。
/// 视觉风格参考飞书截图工具栏：浅色圆角条、单色图标、分组分隔、红叉取消 / 绿勾完成。
struct AnnotationToolbarView: View {
    @ObservedObject var state: CaptureSessionState

    var body: some View {
        HStack(spacing: 2) {
            // 标注工具
            ForEach(AnnotationTool.allCases) { tool in
                if tool == .mosaic {
                    MosaicToolButton(state: state)
                } else {
                    ToolbarButton(systemName: tool.iconName,
                                  help: tool.label,
                                  selected: state.currentTool == tool) {
                        state.currentTool = (state.currentTool == tool) ? nil : tool
                    }
                }
            }

            separator

            // 颜色 + 粗细
            ColorWell(color: $state.color)
            LineWidthWell(lineWidth: $state.lineWidth)

            separator

            // 输出动作
            ToolbarButton(systemName: "text.viewfinder", help: "文字识别（OCR）") { state.onOCR() }
            ToolbarButton(systemName: "pin", help: "钉在桌面") { state.onPin() }
            ToolbarButton(systemName: "square.and.arrow.down", help: "保存为文件（PNG）") { state.onSave() }

            separator

            // 撤销 / 重做
            ToolbarButton(systemName: "arrow.uturn.backward", help: "撤销",
                          disabled: !state.canUndo) { state.onUndo() }
            ToolbarButton(systemName: "arrow.uturn.forward", help: "重做",
                          disabled: !state.canRedo) { state.onRedo() }

            separator

            // 取消（红） / 完成（绿）
            ToolbarButton(systemName: "xmark", help: "取消", tint: .red) { state.onCancel() }
            ToolbarButton(systemName: "checkmark", help: "完成（复制到剪贴板）", tint: Color(red: 0.18, green: 0.7, blue: 0.32)) {
                state.onCopy()
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.22), radius: 10, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
        )
        .environment(\.colorScheme, .light)
        .fixedSize()
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 3)
    }
}

/// 取色器：与按钮同宽的小圆点，显示当前颜色；点击弹出预设色板。
/// 不使用系统 `NSColorPanel`，避免它接管 key 窗口导致截图覆盖层异常。
private struct ColorWell: View {
    @Binding var color: Color
    @State private var open = false

    private let presets: [Color] = [
        .red, .orange, .yellow, .green, .cyan,
        .blue, .purple, .pink, .black, .white
    ]

    var body: some View {
        Button { open.toggle() } label: {
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("颜色")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 10), count: 5),
                      spacing: 10) {
                ForEach(presets.indices, id: \.self) { i in
                    let c = presets[i]
                    Circle()
                        .fill(c)
                        .frame(width: 20, height: 20)
                        .overlay(Circle().stroke(Color.primary.opacity(0.25),
                                                 lineWidth: c == .white ? 1 : 0))
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: color == c ? 2.5 : 0)
                            .padding(-3))
                        .contentShape(Circle())
                        .onTapGesture { color = c; open = false }
                }
            }
            .padding(12)
            .environment(\.colorScheme, .light)
        }
    }
}

/// 粗细调节：按钮显示当前粗细图标；点击弹出滑条拖动（与取色器一致的交互）。
private struct LineWidthWell: View {
    @Binding var lineWidth: CGFloat
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "lineweight")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Color.primary.opacity(0.8))
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("粗细")
        .onHover { hovering = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            HStack(spacing: 10) {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                Slider(value: $lineWidth, in: 1...20)
                    .frame(width: 150)
                Image(systemName: "plus").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .environment(\.colorScheme, .light)
        }
    }
}

/// 马赛克工具按钮（仿取色板交互）：
/// - 未选中时点击 → 选中马赛克工具（沿用当前样式，默认像素块）；
/// - 已选中时点击 → 弹出样式选择框切换效果；
/// - 按钮图标实时跟随当前样式（像素块 / 毛玻璃 …）。
private struct MosaicToolButton: View {
    @ObservedObject var state: CaptureSessionState
    @State private var open = false
    @State private var hovering = false

    private var selected: Bool { state.currentTool == .mosaic }

    private var foreground: Color {
        selected ? .accentColor : Color.primary.opacity(0.8)
    }
    private var fill: Color {
        if selected { return Color.accentColor.opacity(0.15) }
        return hovering ? Color.primary.opacity(0.08) : .clear
    }

    var body: some View {
        Button {
            if selected { open.toggle() } else { state.currentTool = .mosaic }
        } label: {
            Image(systemName: state.mosaicStyle.iconName)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(foreground)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("马赛克（再次点击切换样式）")
        .onHover { hovering = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(MosaicStyle.allCases) { s in
                    Button { state.mosaicStyle = s; open = false } label: {
                        HStack(spacing: 8) {
                            Image(systemName: s.iconName).frame(width: 16)
                            Text(s.label)
                            Spacer(minLength: 12)
                            Image(systemName: "checkmark")
                                .opacity(s == state.mosaicStyle ? 1 : 0)
                        }
                        .font(.system(size: 13))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(width: 130, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .environment(\.colorScheme, .light)
        }
    }
}

/// 工具栏单个图标按钮：支持悬停浅灰底、选中淡蓝底、禁用态、自定义着色。
private struct ToolbarButton: View {
    let systemName: String
    var help: String = ""
    var tint: Color? = nil
    var selected: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    @State private var hovering = false

    private var foreground: Color {
        if disabled { return Color.primary.opacity(0.3) }
        if let tint { return tint }
        return selected ? .accentColor : Color.primary.opacity(0.8)
    }

    private var fill: Color {
        if selected { return Color.accentColor.opacity(0.15) }
        return hovering && !disabled ? Color.primary.opacity(0.08) : .clear
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(foreground)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .onHover { hovering = $0 }
    }
}
