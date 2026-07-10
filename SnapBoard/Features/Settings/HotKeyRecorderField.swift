import SwiftUI
import Carbon.HIToolbox

/// 快捷键录制控件：点击进入录制态，按下「修饰键+主键」即完成录制；Esc 取消。
/// 要求至少含 ⌘/⌃/⌥ 之一（纯 ⇧ 或无修饰不接受），避免误触发系统/常规输入。
struct HotKeyRecorderField: NSViewRepresentable {
    let binding: HotKeyBinding
    let onRecord: (HotKeyBinding) -> Void

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.binding = binding
        view.onRecord = onRecord
        return view
    }

    func updateNSView(_ nsView: RecorderView, context: Context) {
        nsView.onRecord = onRecord
        // 外部绑定变化（如「恢复默认」）即使正处于录制态也要退出并刷新显示。
        if nsView.binding != binding {
            nsView.binding = binding
            nsView.isRecording = false
        }
    }

    final class RecorderView: NSView {
        var onRecord: ((HotKeyBinding) -> Void)?
        var binding: HotKeyBinding? { didSet { needsDisplay = true } }
        var isRecording = false { didSet { needsDisplay = true } }

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 140, height: 24) }

        // 注意：不要在 becomeFirstResponder 里进入录制态——窗口重开时 AppKit 会自动恢复上次
        // firstResponder，会误触发录制。录制仅由用户点击开启。
        override func resignFirstResponder() -> Bool {
            isRecording = false
            return true
        }

        override func mouseDown(with event: NSEvent) {
            isRecording = true
            window?.makeFirstResponder(self)
        }

        override func keyDown(with event: NSEvent) {
            guard isRecording else { super.keyDown(with: event); return }
            if event.keyCode == UInt16(kVK_Escape) {
                window?.makeFirstResponder(nil)
                return
            }
            let modifiers = HotKeyBinding.carbonModifiers(from: event.modifierFlags)
            // 必须含 ⌘/⌃/⌥ 之一（⇧ 单独不够）。
            let hasPrimary = modifiers & UInt32(cmdKey | controlKey | optionKey) != 0
            guard hasPrimary else {
                NSSound.beep()
                return
            }
            let newBinding = HotKeyBinding(keyCode: UInt32(event.keyCode), modifiers: modifiers)
            binding = newBinding
            onRecord?(newBinding)
            window?.makeFirstResponder(nil)
        }

        override func draw(_ dirtyRect: NSRect) {
            let rect = bounds.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)

            (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12)
                         : NSColor.unemphasizedSelectedContentBackgroundColor).setFill()
            path.fill()
            (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
            path.lineWidth = isRecording ? 1.5 : 1
            path.stroke()

            let text: String
            let color: NSColor
            if isRecording {
                text = "按下快捷键…"
                color = .controlAccentColor
            } else if let binding {
                text = binding.displayString
                color = .labelColor
            } else {
                text = "未设置"
                color = .secondaryLabelColor
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: color
            ]
            let size = (text as NSString).size(withAttributes: attrs)
            let origin = NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
            (text as NSString).draw(at: origin, withAttributes: attrs)
        }
    }
}
