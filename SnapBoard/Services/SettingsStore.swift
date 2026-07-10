import Foundation

/// 设置存储：统一封装 `UserDefaults`，强类型 key + 默认值。
/// key 设为 internal，便于 SwiftUI 视图用 `@AppStorage` 复用同一份键。
final class SettingsStore: ObservableObject {
    enum Keys {
        static let didCompleteOnboarding = "didCompleteOnboarding"
        static let clipboardHistoryLimit = "clipboardHistoryLimit"
        static let clipboardPaused = "clipboardPaused"
        static let clipboardPersist = "clipboardPersist"
        static let showDockIcon = "showDockIcon"
        static let lastSaveDirectoryPath = "lastSaveDirectoryPath"
        static func hotKey(_ action: HotKeyService.Action) -> String { "hotkey.\(action.rawValue)" }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.clipboardHistoryLimit: 10,
            Keys.clipboardPaused: false,
            Keys.clipboardPersist: true,
            Keys.showDockIcon: false
        ])
    }

    var didCompleteOnboarding: Bool {
        get { defaults.bool(forKey: Keys.didCompleteOnboarding) }
        set { defaults.set(newValue, forKey: Keys.didCompleteOnboarding) }
    }

    var clipboardHistoryLimit: Int {
        get { defaults.integer(forKey: Keys.clipboardHistoryLimit) }
        set { defaults.set(newValue, forKey: Keys.clipboardHistoryLimit) }
    }

    /// 暂停记录剪贴板（G-03）。
    var clipboardPaused: Bool {
        get { defaults.bool(forKey: Keys.clipboardPaused) }
        set { defaults.set(newValue, forKey: Keys.clipboardPaused) }
    }

    /// 退出后保留历史（G-03）。关闭则下次启动清空。
    var clipboardPersist: Bool {
        get { defaults.bool(forKey: Keys.clipboardPersist) }
        set { defaults.set(newValue, forKey: Keys.clipboardPersist) }
    }

    /// 在程序坞显示图标（G-05）。
    var showDockIcon: Bool {
        get { defaults.bool(forKey: Keys.showDockIcon) }
        set { defaults.set(newValue, forKey: Keys.showDockIcon) }
    }

    // MARK: 截图保存目录（M2-05）

    /// 系统默认「下载」目录。
    var defaultDownloadsDirectory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    /// 上一次保存面板所在目录路径；首次为空。仅用于设置保存面板初始位置。
    var lastSaveDirectoryPath: String? {
        get { defaults.string(forKey: Keys.lastSaveDirectoryPath) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.lastSaveDirectoryPath) }
            else { defaults.removeObject(forKey: Keys.lastSaveDirectoryPath) }
        }
    }

    /// 保存面板初始目录：上次目录（仍存在）优先，否则默认「下载」。
    var initialSaveDirectory: URL {
        if let path = lastSaveDirectoryPath {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return defaultDownloadsDirectory
    }

    // MARK: 全局快捷键（M2-06）

    /// 取某动作的快捷键绑定；未自定义则回退到出厂默认。
    func hotKeyBinding(for action: HotKeyService.Action) -> HotKeyBinding {
        if let data = defaults.data(forKey: Keys.hotKey(action)),
           let binding = try? JSONDecoder().decode(HotKeyBinding.self, from: data) {
            return binding
        }
        return HotKeyService.defaultBindings[action]!
    }

    func setHotKeyBinding(_ binding: HotKeyBinding, for action: HotKeyService.Action) {
        if let data = try? JSONEncoder().encode(binding) {
            defaults.set(data, forKey: Keys.hotKey(action))
        }
    }

    /// 清除自定义，恢复出厂默认。
    func resetHotKeyBinding(for action: HotKeyService.Action) {
        defaults.removeObject(forKey: Keys.hotKey(action))
    }

    /// 全部动作的当前绑定（自定义优先，否则默认）。
    func allHotKeyBindings() -> [HotKeyService.Action: HotKeyBinding] {
        var result: [HotKeyService.Action: HotKeyBinding] = [:]
        for action in HotKeyService.Action.allCases {
            result[action] = hotKeyBinding(for: action)
        }
        return result
    }
}
