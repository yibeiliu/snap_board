# SnapBoard

常驻 macOS 菜单栏的轻量效率工具，主打**截图标注**、**剪贴板历史**与**屏幕取色**，交互体验对齐飞书截图。原生 Swift + SwiftUI 开发，全部数据本地存储、绝不联网。

> 仓库名 `snap_board`，应用代号 **SnapBoard**。

---

## ✨ 功能特性

### 截图与标注
- **区域框选**：拖动框选任意区域，支持八向控制点缩放、空白处整体拖动。
- **智能窗口识别**：单击即截取光标下最上层窗口（基于 CGWindowList 前→后 z-order，命中稳定）。
- **标注工具**：画笔、直线、箭头、矩形、椭圆、荧光笔、**马赛克**（像素块 / 毛玻璃两种风格，可拖动）、**文字**（富文本，可改颜色/字号、拖动、双击再编辑）。
- **撤销 / 重做**：快照式，支持任意编辑回退（⌘Z / ⌘⇧Z）。
- **三指拖动**：触控板三指拖动移动单个元素或整个选框。
- **输出方式**：复制到剪贴板、**钉在桌面**（置顶悬浮窗，可拖动/缩放/无极透明度）、**OCR 文字识别**（Vision 本地识别）、**保存为文件**（系统原生保存面板，支持 Finder 标签、记忆上次目录）。

### 屏幕取色（已合并进截图流程）
- 触发截图后先进入**悬停取色态**：十字精确光标 + 鼠标周围像素放大预览面板。
- 面板实时显示放大像素、当前色值与全局坐标；**Tab** 切换 HEX / RGB / HSL，**⌘C** 复制并关闭。
- **方向键**逐像素微调取色点；左键拖动进入框选，单击截取窗口。

### 剪贴板历史
- 后台轮询监听，**SQLite 持久化**；支持文本、图片、**文件**（显示系统图标与文件名）。
- 弹出式面板，键盘上下选择取用，图片 / 长文本可进入大图预览。
- 单条删除（悬停垃圾桶按钮或 ⌫ 删除选中项）。

### 其它
- **全局快捷键自定义**：录制式设置，支持冲突检测与恢复默认。
- **开机自启动**：基于 `SMAppService`。
- 菜单栏常驻（`LSUIElement`，默认无 Dock 图标）。

---

## ⌨️ 默认快捷键

| 功能 | 快捷键 |
|---|---|
| 截图（含取色） | ⌘⇧A |
| 剪贴板历史 | ⌘⇧V |

> 可在「设置 → 快捷键」中自定义。

---

## 🧱 技术栈

| 项 | 选型 |
|---|---|
| 语言 / UI | Swift + SwiftUI（原生） |
| 截图捕获 | ScreenCaptureKit（`SCScreenshotManager`） |
| 全局快捷键 | Carbon `RegisterEventHotKey`（沙盒可用） |
| OCR | Vision（本地离线） |
| 存储 | SQLite（剪贴板历史）、UserDefaults（设置） |
| 分发 | 面向 Mac App Store，强制 App Sandbox |
| 最低系统 | macOS 14 Sonoma |

---

## 🚀 构建与运行

需要 Xcode 16+ 与 macOS 14+。

```bash
# 克隆
git clone https://github.com/yibeiliu/snap_board.git
cd snap_board

# 构建
xcodebuild -project SnapBoard.xcodeproj -scheme SnapBoard -configuration Debug build

# 或直接用 Xcode 打开
open SnapBoard.xcodeproj
```

首次运行需在「系统设置 → 隐私与安全性 → 屏幕录制」中授权 SnapBoard。

> 开发期若反复弹出屏幕录制授权，建议将构建产物安装到 `/Applications` 独立运行，并保持稳定的开发者签名（详见 `AGENTS.md` §4.5）。

---

## 📁 项目结构

```
SnapBoard/
├─ App/                 # 入口、菜单栏、协调器
├─ Features/
│  ├─ Capture/          # 截图选区、标注、取色、窗口识别
│  ├─ Clipboard/        # 剪贴板监听、SQLite 存储、历史面板
│  ├─ ColorPicker/      # 取色格式定义（取色已并入 Capture）
│  ├─ OCR/              # OCR 结果窗口
│  ├─ Pin/              # 钉在桌面悬浮窗
│  ├─ Onboarding/       # 引导
│  └─ Settings/         # 设置页（通用/剪贴板/快捷键/关于）
├─ Services/            # 截图、快捷键、OCR、权限、保存、设置等系统能力封装
docs/                   # 设计文档、进度、ADR 决策记录
tasks/                  # 功能点拆分任务
```

---

## 🔒 隐私

所有数据（截图、剪贴板、OCR 结果）**仅本地存储**，不联网上传，无任何遥测与埋点。

---

## 📄 License

本项目基于 [Apache License 2.0](./LICENSE) 开源。
