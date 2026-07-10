# M2-02 剪贴板文件类型 + 删除/清空/暂停

- **状态**：◐ 进行中（待验收）｜ **里程碑**：M2 ｜ **涉及需求**：C-02、C-07、C-08
- **依赖**：M1-04 ｜ **先读**：`docs/design.md` §4/§5、`AGENTS.md` §3（security-scoped bookmark）

## 范围
- [x] 文件类型记录（C-02）：复制 Finder 文件 → 记录路径（多文件换行分隔），列表显示系统图标 + 文件名（多文件「首个 等 N 项」），取用回写 fileURL 可在 Finder 粘贴
- [x] 单条删除（C-07）：历史面板 ⌫ / Fn+⌫ 删除选中项（图片同时删文件），预览态不响应避免误删
- [x] 一键清空、暂停记录、退出保留（C-07/C-08）：已在 M1-05 设置页完成

## 实现说明（2026-06-29）
- 沙盒友好方案：写回剪贴板只写 fileURL，由目标应用（Finder）用自身权限粘贴，无需读取文件内容；图标用 `NSWorkspace.icon(forFile:)` 按路径取，不读内容。
- entitlements 增加 `com.apple.security.files.user-selected.read-write`，允许读取剪贴板中的文件 URL。
- DB 复用 `text` 列存放文件路径（换行分隔），未改表结构；`ClipboardItemType` 新增 `.file`。
- 去重签名统一为 `lastSignature`（T:/I:/F: 前缀）。

## 待验收
- [ ] 复制单个/多个文件 → 历史出现文件项（图标+名）→ ⏎ 取用 → Finder 可粘贴
- [ ] ⌫ 删除单条；清空/暂停仍正常

> 备注：当前未用 security-scoped bookmark（路径回写已足够本地场景）；若后续需要文件内容缩略图或更严格上架沙盒，再加 app-scope 书签。
