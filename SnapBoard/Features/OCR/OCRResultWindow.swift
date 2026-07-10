import AppKit
import SwiftUI

/// OCR 结果窗口：展示识别文本（可选中、可滚动），自动复制并支持再次复制。
final class OCRResultWindow: NSWindow {
    var onClose: (() -> Void)?

    init(text: String) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 460, height: 380),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered,
                   defer: false)
        title = "文字识别结果"
        isReleasedWhenClosed = false
        let view = OCRResultView(text: text) { [weak self] in self?.dismiss() }
        contentViewController = NSHostingController(rootView: view)
        setContentSize(NSSize(width: 460, height: 380))
        center()
    }

    func dismiss() {
        onClose?()
        orderOut(nil)
        close()
    }
}

private struct OCRResultView: View {
    let text: String
    let onClose: () -> Void
    @State private var justCopied = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "text.viewfinder")
                Text("文字识别结果").font(.headline)
                Spacer()
                if !text.isEmpty {
                    Text("\(text.count) 字").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()

            if text.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32)).foregroundStyle(.tertiary)
                    Text("未识别到文字").foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    Text(text)
                        .textSelection(.enabled)
                        .font(.system(size: 13))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            }

            Divider()
            HStack {
                if justCopied && !text.isEmpty {
                    Label("已复制到剪贴板", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.caption)
                }
                Spacer()
                Button("复制") { copy() }.disabled(text.isEmpty)
                Button("关闭") { onClose() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 360, minHeight: 280)
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        justCopied = true
    }
}
