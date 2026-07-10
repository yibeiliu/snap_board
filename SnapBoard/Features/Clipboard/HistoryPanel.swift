import AppKit
import SwiftUI

/// 历史面板的视图模型：条目列表 + 当前选中项，供 SwiftUI 与窗口键盘逻辑共用。
@MainActor
final class ClipboardHistoryViewModel: ObservableObject {
    @Published var items: [ClipboardItem] = []
    @Published var selectedIndex: Int = 0
    /// 正在大图预览的图片项；nil 表示未预览。
    @Published var previewItem: ClipboardItem?

    var onUse: ((ClipboardItem) -> Void)?
    var onClose: (() -> Void)?
    var onDelete: ((ClipboardItem) -> Void)?
    /// 文字预览的滚动视图引用，供方向键滚动使用。
    weak var previewScrollView: NSScrollView?

    var isPreviewing: Bool { previewItem != nil }
    var isPreviewingText: Bool { previewItem?.type == .text }

    func moveDown() {
        guard !items.isEmpty else { return }
        selectedIndex = min(selectedIndex + 1, items.count - 1)
        refreshPreviewIfNeeded()
    }

    func moveUp() {
        guard !items.isEmpty else { return }
        selectedIndex = max(selectedIndex - 1, 0)
        refreshPreviewIfNeeded()
    }

    /// → 键：图片弹出大图预览；文字仅在展示不全时进入文字预览。
    func showPreviewForSelection() {
        guard items.indices.contains(selectedIndex) else { return }
        let item = items[selectedIndex]
        guard item.type == .image || item.isTextTruncated else { return }
        previewItem = item
    }

    /// ← / Esc：关闭预览。
    func hidePreview() {
        previewItem = nil
        previewScrollView = nil
    }

    /// 文字预览时用方向键滚动内容。
    func scrollPreviewText(down: Bool) {
        guard let scrollView = previewScrollView else { return }
        let clip = scrollView.contentView
        let docHeight = scrollView.documentView?.frame.height ?? 0
        let step: CGFloat = 56
        var y = clip.bounds.origin.y + (down ? step : -step)
        let maxY = max(0, docHeight - clip.bounds.height)
        y = min(max(0, y), maxY)
        clip.scroll(to: CGPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    /// 预览状态下移动选择时，让预览跟随（非图片则退出预览）。
    private func refreshPreviewIfNeeded() {
        guard previewItem != nil, items.indices.contains(selectedIndex) else { return }
        let item = items[selectedIndex]
        previewItem = item.type == .image ? item : nil
    }

    func confirmSelection() {
        guard items.indices.contains(selectedIndex) else { return }
        onUse?(items[selectedIndex])
    }

    /// 删除当前选中项（C-07）。预览中不响应，避免误删。
    func deleteSelection() {
        guard !isPreviewing, items.indices.contains(selectedIndex) else { return }
        onDelete?(items[selectedIndex])
    }

    func use(_ item: ClipboardItem) {
        onUse?(item)
    }

    /// 删除指定条目（行内删除按钮调用，精确删除该行）。
    func delete(_ item: ClipboardItem) {
        onDelete?(item)
    }

    func close() {
        onClose?()
    }
}

/// 历史面板列表（C-05）：文字显示摘要，图片显示缩略图，键盘高亮 + 点击取用。
struct HistoryListView: View {
    @ObservedObject var viewModel: ClipboardHistoryViewModel

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Divider()
                if viewModel.items.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            if let preview = viewModel.previewItem {
                PreviewOverlay(item: preview, viewModel: viewModel) { viewModel.hidePreview() }
                    .transition(.opacity)
            }
        }
        .frame(width: 420, height: 460)
        .background(.ultraThinMaterial)
    }

    private var header: some View {
        HStack {
            Image(systemName: "doc.on.clipboard")
            Text("剪贴板历史").font(.headline)
            Spacer()
            Text("↑↓ 选择 · → 预览 · ⏎ 取用 · ⌫ 删除 · Esc 关闭")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "tray").font(.system(size: 32)).foregroundStyle(.tertiary)
            Text("暂无剪贴板历史").foregroundStyle(.secondary)
            Text("复制任意文字或图片即可在此查看").font(.caption).foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                        HistoryRow(item: item,
                                   isSelected: index == viewModel.selectedIndex,
                                   onUse: { viewModel.use(item) },
                                   onDelete: { viewModel.delete(item) })
                    }
                }
                .padding(8)
            }
            // 用稳定的条目 id 定位，避免与 ForEach 身份冲突导致删除后重复高亮。
            .onChange(of: viewModel.selectedIndex) { _, newValue in
                guard viewModel.items.indices.contains(newValue) else { return }
                withAnimation(.easeInOut(duration: 0.12)) {
                    proxy.scrollTo(viewModel.items[newValue].id, anchor: .center)
                }
            }
        }
    }
}

/// 单行：缩略图/图标 + 摘要 + 时间；悬停显示删除按钮，点击行取用。
private struct HistoryRow: View {
    let item: ClipboardItem
    let isSelected: Bool
    let onUse: () -> Void
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                titleView
                Text(item.createdAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.85) : Color.clear)
        )
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .contentShape(Rectangle())
        .onTapGesture { onUse() }
        .onHover { hovering = $0 }
    }

    /// 标题：文件类型让「等 N 项」固定可见、文件名截断；其余正常截断。
    @ViewBuilder
    private var titleView: some View {
        if item.type == .file, item.filePaths.count > 1 {
            let name = (item.filePaths[0] as NSString).lastPathComponent
            HStack(spacing: 0) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(" 等 \(item.filePaths.count) 项")
                    .fixedSize()                 // 固定不被截断
                    .layoutPriority(1)
            }
            .font(.system(size: 13))
        } else {
            Text(primaryText)
                .lineLimit(2)
                .truncationMode(.middle)
                .font(.system(size: 13))
        }
    }

    @ViewBuilder
    private var trailing: some View {
        HStack(spacing: 8) {
            if item.type == .image || item.isTextTruncated {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                    .help("按 → 预览")
            }
            if hovering {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("删除此条")
            }
        }
    }

    private var primaryText: String {
        switch item.type {
        case .image: return "图片"
        case .file: return item.fileSummary
        case .text: return item.summary
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch item.type {
        case .text:
            Image(systemName: "text.alignleft")
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.2)))
        case .image:
            if let path = item.imagePath, let nsImage = NSImage(contentsOfFile: path) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "photo")
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.2)))
            }
        case .file:
            // 用系统文件图标（按路径取，不需读取文件内容，沙盒友好）。
            if let path = item.filePaths.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
            } else {
                Image(systemName: "doc")
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.2)))
            }
        }
    }
}

/// 大图 / 长文预览覆盖层（在面板内显示，避免新建窗口导致面板失焦关闭）。
private struct PreviewOverlay: View {
    let item: ClipboardItem
    @ObservedObject var viewModel: ClipboardHistoryViewModel
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.92)).ignoresSafeArea()
            VStack(spacing: 10) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch item.type {
        case .image:
            imageContent
        case .text:
            ScrollableTextView(text: item.text ?? "") { scrollView in
                viewModel.previewScrollView = scrollView
            }
        case .file:
            EmptyView()   // 文件类型不进入预览
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        if let path = item.imagePath, let nsImage = NSImage(contentsOfFile: path) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .onTapGesture { onClose() }
        } else {
            Image(systemName: "photo").font(.system(size: 40)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private var hint: String {
        item.type == .image ? "← / Esc 返回列表" : "↑↓ / 滚轮滚动 · ← / Esc 返回列表"
    }
}

/// 可滚动只读文字视图（AppKit），原生支持鼠标/触摸板滚动；方向键滚动由面板窗口驱动。
private struct ScrollableTextView: NSViewRepresentable {
    let text: String
    let onMakeScrollView: (NSScrollView) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = NSColor.white.withAlphaComponent(0.95)
        textView.font = .systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text

        scrollView.documentView = textView
        onMakeScrollView(scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }
}

/// 承载历史面板的窗口：可成为 key 以接收键盘；上下键选择、回车取用、Esc / 失焦关闭。
final class HistoryPanelWindow: NSWindow, NSWindowDelegate {
    private let viewModel: ClipboardHistoryViewModel

    init(viewModel: ClipboardHistoryViewModel) {
        self.viewModel = viewModel
        super.init(contentRect: CGRect(x: 0, y: 0, width: 420, height: 460),
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        delegate = self

        let host = NSHostingView(rootView: HistoryListView(viewModel: viewModel))
        host.frame = CGRect(x: 0, y: 0, width: 420, height: 460)
        host.wantsLayer = true
        host.layer?.cornerRadius = 12
        host.layer?.masksToBounds = true
        contentView = host
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125:                                 // ↓：文字预览时滚动，否则移动选择
            if viewModel.isPreviewingText { viewModel.scrollPreviewText(down: true) }
            else { viewModel.moveDown() }
        case 126:                                 // ↑
            if viewModel.isPreviewingText { viewModel.scrollPreviewText(down: false) }
            else { viewModel.moveUp() }
        case 124: viewModel.showPreviewForSelection() // → 预览
        case 123: viewModel.hidePreview()        // ← 退出预览
        case 36, 76: viewModel.confirmSelection() // Return / Enter
        case 51, 117: viewModel.deleteSelection() // Delete / Fn+Delete：删除选中项
        case 53:                                  // Esc：先退预览，再关面板
            if viewModel.isPreviewing { viewModel.hidePreview() } else { viewModel.close() }
        default: super.keyDown(with: event)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        viewModel.close()
    }
}
