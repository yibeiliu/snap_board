# M1-05 基础设置

- **状态**：☑ 已验收通过（设置窗口改自管理 NSWindow；修复 Dock 图标关闭时面板「闪退」）
- **里程碑**：M1（MVP）
- **涉及需求**：G-01~G-06（基础项）
- **依赖**：M1-01、M1-04
- **先读**：`docs/design.md` §2 SettingsStore、§6 权限

## 目标
提供一个设置窗口，覆盖 MVP 阶段必需的配置项。

## 范围（做什么）
- [x] `SettingsStore`（`UserDefaults` 封装，强类型 key + 默认值；key 设为 internal 供 `@AppStorage` 复用）。
- [x] 剪贴板：历史条数（10/20/50/100）、退出后是否保留、暂停记录、清空历史（带确认）。(G-03)
- [x] 显示模式：是否在程序坞显示图标（运行时 `setActivationPolicy` 切换）。(G-05)
- [x] 关于页：版本号、屏幕录制权限状态检查（带刷新 + 打开设置）。(G-06)
- [x] 截图默认动作展示 + 保存目录占位说明（完整在 M2-05）。(G-04 基础)
- [x] 通用页：开机自启动开关（接 `SMAppService`，实测以系统行为为准）。

## 实现说明
- 文件：`SnapBoard/Features/Settings/SettingsView.swift`（TabView 三页），删除旧 `SettingsPlaceholderView`。
- 设置项用 `@AppStorage` 直接读写 `SettingsStore.Keys`，与后端共享同一 UserDefaults；副作用（Dock 切换 / 清空 / 自启动）经 `AppCoordinator` 执行。
- 剪贴板：`clipboardPaused` 在 `ClipboardController.handleCaptured` 门控；`clipboardPersist` 关闭时启动清空；清空走 `ClipboardStore.clearAll()`（同时删图片文件）。

## 不做
- 快捷键自定义 UI、开机自启动（M2-06，本期先放开关占位即可）。

## 验收
- [ ] 各设置项可改并即时生效、重启后保留。
- [ ] 权限状态显示准确。

## 完成后
更新 `docs/progress.md` 与状态。M1 完成后回顾里程碑，进入 M2。
