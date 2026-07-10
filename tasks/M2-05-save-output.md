# M2-05 保存为文件

- **状态**：✅ 已完成（已验收）｜ **里程碑**：M2 ｜ **涉及需求**：O-03、G-04
- **依赖**：M1-02、M1-05 ｜ **先读**：`AGENTS.md` §3（文件访问）

## 决策（用户拍板 2026-07-08）
- 触发：截图工具栏新增「保存」图标（`square.and.arrow.down`）。
- 交互（最终）：点保存 → 弹**系统原生 `NSSavePanel`**（标题「保存」、含 Finder 标签栏），沙盒下由保存面板授予写入权限（符合 §3，无需硬编码路径/bookmark）。
- 默认文件名：`screenshot-yyyyMMdd-HHmmss.png`；格式 **PNG**（待确认 #5 收敛为 PNG）。
- 位置：默认**上次保存目录**（存 `lastSaveDirectoryPath`），首次为**下载（~/Downloads）**；可选任意文件夹。
- 保存后在访达中高亮文件作为反馈。

## 范围
- [x] 工具栏「保存」按钮 → 渲染选区+标注 → `NSSavePanel` → 写 PNG
- [x] `ImageSaveService`：PNG 编码、写盘、应用 Finder 标签（`tagNames`）
- [x] 保存面板：默认文件名 / 标签栏 / 位置记忆上次目录（首次下载）
- [x] `SettingsStore.lastSaveDirectoryPath` + `initialSaveDirectory`

## 备注
- 上一轮曾实现「设置里固定保存目录（bookmark）」，因改为面板每次选位置并记忆上次目录而移除（冗余）。下载目录 entitlement 保留（无害）。

## 验收
- [x] 截图后点「保存」→ 原生面板（默认名/标签/位置）→ 保存出图含标注、标签生效
- [x] 位置默认上次目录，首次为下载
- [x] 取消面板不产生文件、不报错
