import SwiftUI

/// 设置窗口（M1-05，G-01~G-06 基础项）：通用 / 剪贴板 / 关于 三页。
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("通用", systemImage: "gearshape") }
            HotKeySettingsTab()
                .tabItem { Label("快捷键", systemImage: "keyboard") }
            ClipboardSettingsTab()
                .tabItem { Label("剪贴板", systemImage: "doc.on.clipboard") }
            AboutTab()
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 360)
    }
}

// MARK: 通用
private struct GeneralSettingsTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @AppStorage(SettingsStore.Keys.showDockIcon) private var showDockIcon = false
    @State private var launchAtLogin = false

    var body: some View {
        Form {
            Section("显示") {
                Toggle("在程序坞显示图标", isOn: $showDockIcon)
                    .onChange(of: showDockIcon) { _, _ in coordinator.applyDockIconPreference() }
                Text("关闭后 SnapBoard 仅在菜单栏显示。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("启动") {
                Toggle("开机时自动启动 SnapBoard", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        coordinator.permissions.setLoginItem(enabled: newValue)
                    }
            }
            Section("截图") {
                LabeledContent("默认动作", value: "框选后回车 → 复制到剪贴板")
                Text("点工具栏「保存」时会弹出保存面板，可选文件名、标签与位置（默认上次目录）。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = coordinator.permissions.isLoginItemEnabled }
    }
}

// MARK: 快捷键
private struct HotKeySettingsTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var bindings: [HotKeyService.Action: HotKeyBinding] = [:]
    @State private var conflictMessage: String?

    var body: some View {
        Form {
            Section("全局快捷键") {
                ForEach(HotKeyService.Action.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        HStack(spacing: 8) {
                            HotKeyRecorderField(binding: bindings[action] ?? HotKeyService.defaultBindings[action]!) { newBinding in
                                record(action, newBinding)
                            }
                            .frame(width: 140, height: 24)
                            Button {
                                // 先结束可能正在进行的录制（清掉录制框焦点），再重置并刷新。
                                NSApp.keyWindow?.makeFirstResponder(nil)
                                coordinator.resetHotKey(action)
                                reload()
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            .buttonStyle(.borderless)
                            .help("恢复默认")
                        }
                    }
                }
                Text("点击右侧方框后按下组合键录制（需含 ⌘/⌃/⌥）。Esc 取消录制。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { reload() }
        .alert("快捷键冲突", isPresented: Binding(
            get: { conflictMessage != nil },
            set: { if !$0 { conflictMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(conflictMessage ?? "")
        }
    }

    private func reload() {
        var result: [HotKeyService.Action: HotKeyBinding] = [:]
        for action in HotKeyService.Action.allCases {
            result[action] = coordinator.hotKeyBinding(for: action)
        }
        bindings = result
    }

    private func record(_ action: HotKeyService.Action, _ binding: HotKeyBinding) {
        switch coordinator.updateHotKey(action, to: binding) {
        case .ok:
            bindings[action] = binding
        case .conflict:
            conflictMessage = "「\(binding.displayString)」已被其他动作占用，请换一个组合键。"
            reload()
        case .failed:
            conflictMessage = "「\(binding.displayString)」注册失败，可能已被系统或其他 App 占用。"
            reload()
        }
    }
}

// MARK: 剪贴板
private struct ClipboardSettingsTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @AppStorage(SettingsStore.Keys.clipboardHistoryLimit) private var historyLimit = 10
    @AppStorage(SettingsStore.Keys.clipboardPaused) private var paused = false
    @AppStorage(SettingsStore.Keys.clipboardPersist) private var persist = true
    @State private var showClearConfirm = false

    var body: some View {
        Form {
            Section("历史") {
                Picker("保留条数", selection: $historyLimit) {
                    Text("10 条").tag(10)
                    Text("20 条").tag(20)
                    Text("50 条").tag(50)
                    Text("100 条").tag(100)
                }
                Toggle("暂停记录", isOn: $paused)
                Toggle("退出后保留历史", isOn: $persist)
                Text("关闭「退出后保留历史」后，下次启动将清空历史。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("清空历史…", role: .destructive) { showClearConfirm = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("确定清空全部剪贴板历史？此操作不可撤销。",
                            isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空", role: .destructive) { coordinator.clearClipboardHistory() }
            Button("取消", role: .cancel) {}
        }
    }
}

// MARK: 关于
private struct AboutTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var permissionGranted = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "scissors")
                .font(.system(size: 42))
                .foregroundStyle(.tint)
            Text("SnapBoard").font(.title2).bold()
            Text("版本 \(version)").font(.caption).foregroundStyle(.secondary)

            Divider().padding(.vertical, 4)

            HStack {
                Circle()
                    .fill(permissionGranted ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                Text("屏幕录制权限：\(permissionGranted ? "已授权" : "未授权")")
                Spacer()
                Button("刷新") { refreshPermission() }
                if !permissionGranted {
                    Button("打开设置") { openScreenRecordingSettings() }
                }
            }
            .font(.callout)
            .padding(.horizontal, 24)

            Spacer()
        }
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { refreshPermission() }
    }

    private func refreshPermission() {
        permissionGranted = coordinator.permissions.hasScreenRecordingPermission
    }

    private func openScreenRecordingSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }
}
