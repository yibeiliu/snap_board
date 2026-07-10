# M1-01 菜单栏 + 全局快捷键框架

- **状态**：◐ 代码完成，待你在 Xcode 运行验收
- **里程碑**：M1（MVP）
- **涉及需求**：F-01、F-02、F-03
- **依赖**：无（项目第一个任务）
- **先读**：`AGENTS.md` §3 沙盒铁律、`docs/design.md` §1/§2

## 目标
搭起 App 主框架：菜单栏图标、菜单项、全局快捷键注册、首次启动权限引导。

## 范围（做什么）
- [x] App 配置为 `LSUIElement` 菜单栏 App（无 Dock 图标）。→ `INFOPLIST_KEY_LSUIElement=YES`
- [x] 菜单栏图标 + 菜单（截图 / 剪贴板历史 / 设置 / 关于 / 退出）。(F-01) → `MenuBarContent.swift`（SwiftUI `MenuBarExtra`）
- [x] `HotKeyService`：`RegisterEventHotKey` 注册 `⌘⇧A` / `⌘⇧V`，回调到 `AppCoordinator`。(F-02)
- [x] `AppCoordinator`：串联入口，截图/剪贴板暂为占位日志。
- [x] `PermissionService` + 首次启动引导：屏幕录制权限、开机自启动开关。(F-03) → `OnboardingView.swift`

## 不做
- 截图/剪贴板的实际功能（后续任务）。
- 快捷键自定义 UI（M2-06）。

## 验收
- [ ] 启动后仅出现菜单栏图标，无 Dock 图标。
- [ ] 菜单项齐全且可点击（功能可占位）。
- [ ] 按 `⌘⇧A` / `⌘⇧V` 能触发对应回调（日志可见）。
- [ ] 首次启动出现权限引导流程。
- [ ] 符合沙盒约束（快捷键用 Carbon API）。

## 完成后
更新 `docs/progress.md` 与本文件状态，下一步进入 `M1-02-capture.md`。
