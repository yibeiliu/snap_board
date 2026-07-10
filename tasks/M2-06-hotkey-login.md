# M2-06 快捷键自定义 + 开机自启动

- **状态**：✅ 已完成（已验收）｜ **里程碑**：M2 ｜ **涉及需求**：G-01、G-02
- **依赖**：M1-01、M1-05 ｜ **先读**：`AGENTS.md` §3（HotKey/SMAppService）

## 范围
- [x] 快捷键自定义 UI（截图 / 剪贴板 / 取色器），与 HotKeyService 联动重新注册（G-01）
- [x] 开机自启动开关，基于 `SMAppService`（G-02，M1-05 已实现，本任务确认可用）

## 实现说明（2026-07-08）
- 模型：`HotKeyBinding{ keyCode, modifiers }`（Carbon 掩码），`HotKeyService.defaultBindings` 出厂默认（截图 ⌘⇧A / 剪贴板 ⌘⇧V / 取色 ⌘⇧C）。
- 服务：`HotKeyService.start(bindings:)` 按绑定注册；`updateBinding(_:for:)` 运行时注销旧的再注册新的（返回是否成功）。
- 持久化：`SettingsStore` 以 `hotkey.<action>` 存 JSON；`hotKeyBinding/setHotKeyBinding/resetHotKeyBinding/allHotKeyBindings`。
- 录制控件：`HotKeyRecorderField`（NSViewRepresentable）点击进入录制，按下组合键（需含 ⌘/⌃/⌥，Esc 取消）即回调；显示 `⌘⇧A` 样式。
- 设置「快捷键」页：三动作各一行（录制框 + 恢复默认按钮）；`AppCoordinator.updateHotKey` 做**跨动作冲突检测**（占用→弹窗提示并回滚），注册失败也提示。
- 菜单：移除写死的 `keyboardShortcut`（改由全局热键统一处理，避免过期显示 + 双触发）。

## 踩坑记录（2026-07-09）
- 重开设置显示「按下快捷键…」：录制态原绑在 `becomeFirstResponder`，窗口重开时 AppKit 自动恢复上次 firstResponder 误触发 → 改为**仅鼠标点击开启录制**。
- 「恢复默认」点了不刷新：SwiftUI 按钮点击不会让录制 NSView 交出焦点，卡在录制态且 `updateNSView` 挡住刷新 → ① 重置前 `NSApp.keyWindow?.makeFirstResponder(nil)` 结束录制；② `updateNSView` 检测外部绑定变化即强制退出录制并刷新（`isRecording` 去掉 private setter）。

## 验收
- [x] 设置「快捷键」页录制新组合 → 立即生效（按新键触发对应功能）
- [x] 重启 App 后自定义仍生效（持久化）
- [x] 设成与另一动作相同的键 → 冲突弹窗并保持原绑定
- [x] 点「恢复默认」→ 回到出厂快捷键
- [x] 开机自启动开关可正常开/关（设置「通用」页）
