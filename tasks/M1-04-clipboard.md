# M1-04 剪贴板历史（文字 + 图片）

- **状态**：☑ 代码完成，待你验收
- **里程碑**：M1（MVP）
- **涉及需求**：C-01~C-05、C-09
- **依赖**：M1-01（快捷键入口）；**ADR-001 存储选型需先拍板**
- **先读**：`AGENTS.md` §3/§4、`docs/design.md` §4/§5、`docs/adr/001-clipboard-storage.md`

## 目标
后台监听剪贴板，记录文字与图片，快捷键唤起历史面板可重新取用，重启后保留。

## 范围（做什么）
- [x] `PasteboardMonitor`：后台串行队列 `DispatchSourceTimer` 轮询 `changeCount`（0.4s），变化时读取；**不阻塞主线程**；连续相同文字去重。(C-01)
- [x] 记录类型：纯文本、图片（富文本本期降级纯文本，见待确认 #6）。(C-02)
- [x] 条数可配置（默认 10，读 `SettingsStore.clipboardHistoryLimit`），超出滚动淘汰并删图片文件。(C-03)
- [x] 持久化：SQLite（ADR-001）实现 `ClipboardStore`，图片存容器内 PNG，库存路径；重启后历史仍在。(C-04)
- [x] `HistoryPanel`：`⌘⇧V` 唤起，文字显示摘要、图片显示缩略图。(C-05)
- [x] 键盘上下选择 + 回车取用、`Esc` 关闭、失焦自动关闭。(C-09)
- [x] 点击/回车某条 → 写回剪贴板（并抑制自身回写引发的重复记录）。

## 实现说明
- 文件：`SnapBoard/Features/Clipboard/` 下 `ClipboardItem` / `ClipboardStore`(SQLite) / `PasteboardMonitor` / `HistoryPanel`(VM+SwiftUI+窗口) / `ClipboardController`。
- 数据库：沙盒容器 `Application Support/SnapBoard/clipboard.sqlite`，图片在同目录 `images/`。
- 去重 + 自身回写抑制：文字按内容签名去重；取用回写后 `suppressNextChange()` 跳过下一次变化。

## 不做
- 文件类型（M2-02）、删除/清空/暂停（M2-02）、搜索（M3-02）、自动粘贴（M3-03）。

## 验收
- [ ] 复制文字/图片后历史自动出现，去重正确。
- [ ] 重启 App 后历史仍在。
- [ ] 面板唤起 < 150ms；轮询不卡主线程。
- [ ] 取用后内容正确回到系统剪贴板。

## 完成后
更新 `docs/progress.md` 与状态。
