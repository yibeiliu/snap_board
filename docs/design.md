# docs/design.md — SnapBoard 全局架构设计

> 状态：**框架草稿**（待补全 / 待评审）。
> 本文件是所有功能点的共同地基。**先把本文件评审定稿，再开始拆功能点实现**，否则各模块会各画各的、互相打架。
> 标 `🟡待定` 的地方需要先做技术验证或决策（多数对应 `AGENTS.md` §6 待确认清单）。

---

## 1. 总体结构

```
App 启动（LSUIElement 菜单栏 App）
        │
        ▼
  AppCoordinator ───┬── MenuBarController（菜单栏图标 + 菜单）
                    ├── HotKeyService（全局快捷键，Carbon RegisterEventHotKey）
                    ├── PermissionService（屏幕录制 / 文件 权限状态）
                    ├── SettingsStore（UserDefaults）
                    │
       ┌────────────┴───────────────┬───────────────────┐
       ▼                            ▼                   ▼
  截图模块 Capture            剪贴板模块 Clipboard      取色器 ColorPicker
  - CaptureService            - PasteboardMonitor       - ColorPickerService
    (ScreenCaptureKit)          (轮询 changeCount)
  - SelectionOverlay          - ClipboardStore
  - AnnotationCanvas            (持久化 §5)
  - OutputActions             - HistoryPanel (UI)
    (复制/钉桌面/保存/OCR)
       │
       └── OCRService (Vision)  ←── 截图模块复用
```

### 模块清单
| 模块 | 职责 | 关键功能编号 |
|---|---|---|
| App 框架 | 菜单栏、全局入口、首次引导 | F-01 ~ F-03 |
| Capture（截图标注） | 选区 / 标注 / 输出动作 | S-*, A-*, O-* |
| Clipboard（剪贴板历史） | 监听 / 存储 / 历史面板 | C-* |
| ColorPicker（取色器） | 取色放大镜 / 格式输出 | P-* |
| Settings（设置） | 各项配置 | G-* |
| 共享 Service | 快捷键 / 权限 / OCR / 存储 | 跨模块 |

---

## 2. 共享 Service 约定

> 所有系统能力封装成 Service，View / ViewModel 不直接碰系统 API（见 AGENTS.md §5）。

- **HotKeyService**：注册/注销全局快捷键，回调到 AppCoordinator。基于 `RegisterEventHotKey`。
- **PermissionService**：查询/引导屏幕录制权限；文件访问 bookmark 管理。
- **OCRService**：封装 Vision，输入 `CGImage` → 输出识别文本（中英文）。截图模块和未来功能共用。
- **SettingsStore**：`UserDefaults` 封装，强类型 key，提供默认值。

---

## 3. 截图模块设计

- **选区层 SelectionOverlay**：每块屏幕一个全屏透明置顶窗口（多显示器，S-04），暗色遮罩 + 高亮选区 + 实时尺寸（S-02）+ 8 控制点（S-03）。
- **捕获 CaptureService**：ScreenCaptureKit 抓取选区像素。
- **标注层 AnnotationCanvas**：标注元素用**数据模型 + 重绘**方式（而非直接画在位图上），以支持撤销/重做（A-06）与元素编辑（A-08）。
  - 元素模型：`AnnotationElement`（画笔/形状/文字/马赛克/高亮 的统一抽象）。
  - 撤销重做：命令栈或元素数组快照。
- **输出 OutputActions**：复制（O-01）/ 钉桌面（O-02，独立置顶 NSWindow）/ 保存文件（O-03）/ OCR（O-04）。
- **`Enter` 默认行为（已定）**：框选完成后按 `Enter` = **直接复制到剪贴板并结束截图**。标注需在确认前主动进入工具栏操作。
- 🟡待定：保存格式（#5）。

---

## 4. 剪贴板模块设计

- **PasteboardMonitor**：定时轮询 `NSPasteboard.general.changeCount`，变化时读取并入库。
  - 轮询间隔 🟡待定（建议 ~0.3–0.5s，权衡实时性与功耗），**必须在后台队列**，不阻塞主线程。
  - 去重：连续相同内容不重复记录。
- **数据模型 ClipboardItem**：`id / type(text|image|file) / 摘要 / 创建时间 / 内容引用`。
- **ClipboardStore**：持久化（见 §5），按"条数上限"滚动淘汰（C-03）。
- **HistoryPanel**：列表 UI，文字摘要 / 图片缩略图 / 文件名+图标（C-05），键盘上下+回车取用、Esc 关闭（C-09）。
- 🟡待定：富文本处理（#6）、密码内容忽略（#3）、自动粘贴（#2，默认不做）、历史上限（#4）。

---

## 5. 数据与存储

| 数据 | 方案 | 备注 |
|---|---|---|
| 剪贴板文字 / 元数据 | **SQLite**（ADR-001 已采纳） | 见 `adr/001-clipboard-storage.md` |
| 剪贴板图片 | 存为文件，库里存路径 + 缩略图 | 沙盒容器内 |
| 剪贴板文件类型 | 存路径引用 + **security-scoped bookmark** | 🟡沙盒可行性待验证 |
| 设置项 | `UserDefaults` | 见 SettingsStore |

> 存储选型已由 ADR-001 拍板：**SQLite**。

---

## 6. 权限与首次引导

| 权限 | 用途 | 时机 |
|---|---|---|
| 屏幕录制 | 截图捕获 | 首次截图前引导 |
| 文件访问 | 保存截图 / 记录文件 | 按需，用户选择目录或 bookmark |
| 辅助功能 | 仅"自动粘贴"需要 | 🟡默认不做 |

---

## 7. 待补全清单（评审时填）

- [ ] 标注元素数据模型字段最终定义
- [ ] 撤销/重做实现方式（命令栈 vs 快照）拍板
- [x] 存储选型 ADR-001 → **SQLite**
- [x] 截图 Enter 默认行为 → **直接复制**
- [ ] 剪贴板轮询间隔定值
- [ ] 多显示器坐标系 / 缩放（Retina）处理细节
- [ ] 钉桌面窗口的层级与交互细节
