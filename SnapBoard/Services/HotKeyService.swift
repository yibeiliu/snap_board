import AppKit
import Carbon.HIToolbox

/// 一个全局快捷键绑定：物理键码 + Carbon 修饰键掩码（cmdKey/shiftKey/optionKey/controlKey）。
struct HotKeyBinding: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
}

/// 全局快捷键服务。使用 Carbon `RegisterEventHotKey`——沙盒可用，无需辅助功能权限。
/// 见 AGENTS.md §3 沙盒铁律。支持运行时动态改绑（M2-06）。
final class HotKeyService {
    enum Action: UInt32, CaseIterable {
        case capture = 1
        case clipboard = 2

        var title: String {
            switch self {
            case .capture: return "截图"
            case .clipboard: return "剪贴板历史"
            }
        }
    }

    /// 出厂默认快捷键：截图 ⌘⇧A、剪贴板 ⌘⇧V。
    static let defaultBindings: [Action: HotKeyBinding] = [
        .capture: HotKeyBinding(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | shiftKey)),
        .clipboard: HotKeyBinding(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey | shiftKey))
    ]

    private var hotKeyRefs: [Action: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private var onTrigger: ((Action) -> Void)?

    /// 按给定绑定注册全部快捷键。
    func start(bindings: [Action: HotKeyBinding], onTrigger: @escaping (Action) -> Void) {
        self.onTrigger = onTrigger
        installHandlerIfNeeded()
        for action in Action.allCases {
            let binding = bindings[action] ?? Self.defaultBindings[action]!
            _ = register(action, binding: binding)
        }
    }

    func stop() {
        for ref in hotKeyRefs.values { UnregisterEventHotKey(ref) }
        hotKeyRefs.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    /// 运行时把某个动作改绑到新快捷键；先注销旧的再注册新的。返回是否注册成功。
    @discardableResult
    func updateBinding(_ binding: HotKeyBinding, for action: Action) -> Bool {
        if let ref = hotKeyRefs[action] {
            UnregisterEventHotKey(ref)
            hotKeyRefs[action] = nil
        }
        return register(action, binding: binding)
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event,
                              EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID),
                              nil,
                              MemoryLayout<EventHotKeyID>.size,
                              nil,
                              &hotKeyID)
            let service = Unmanaged<HotKeyService>.fromOpaque(userData).takeUnretainedValue()
            if let action = Action(rawValue: hotKeyID.id) {
                DispatchQueue.main.async { service.onTrigger?(action) }
            }
            return noErr
        }, 1, &spec, selfPtr, &eventHandler)
    }

    @discardableResult
    private func register(_ action: Action, binding: HotKeyBinding) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x534E4150), id: action.rawValue) // 'SNAP'
        let status = RegisterEventHotKey(binding.keyCode, binding.modifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            hotKeyRefs[action] = ref
            return true
        }
        NSLog("[SnapBoard] 注册快捷键失败 action=\(action.rawValue) status=\(status)")
        return false
    }
}

// MARK: - 显示与转换

extension HotKeyBinding {
    /// 人类可读的组合键字符串，如 "⌘⇧A"（修饰键顺序遵循 Apple HIG：⌃⌥⇧⌘）。
    var displayString: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        s += HotKeyBinding.keyName(for: keyCode)
        return s
    }

    /// 由 NSEvent 修饰键构造 Carbon 掩码。
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    /// 键码 → 可读名。覆盖字母/数字/常用特殊键，其余回退到 "Key<码>"。
    static func keyName(for keyCode: UInt32) -> String {
        let map: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_Escape: "⎋", kVK_ForwardDelete: "⌦",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
            kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
            kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
            kVK_ANSI_Grave: "`",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12"
        ]
        return map[Int(keyCode)] ?? "Key\(keyCode)"
    }
}
