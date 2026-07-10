# AGENTS.md — SnapBoard 项目铁律

> 本文件是项目的"宪法"。**任何 AI 会话在开始写代码前，必须先读本文件。**
> 这里只放"永远成立、跨所有功能点的约束"。具体架构见 `docs/design.md`，任务见 `tasks/`。

---

## 0. 怎么用这套文档（AI 工作流）

每次新会话按以下顺序恢复记忆，再开工：

1. 读 `AGENTS.md`（本文件）—— 全局铁律。
2. 读 `docs/design.md` 中与当前任务相关的章节 —— 架构约定。
3. 读 `docs/progress.md` —— 当前进度、上次停在哪。
4. 读 `tasks/<当前任务>.md` —— 本次要做的具体事。
5. 实现 → 完成后**更新** `docs/progress.md` 和对应 task 的状态。
6. 若做了影响全局的技术决策，新增一条 `docs/adr/NNN-xxx.md`。

> 原则：不要指望模型"记得"，每次都从磁盘读回该记住的东西。
> 单个功能点尽量在一个干净会话内完成，避免上下文越堆越脏。

---

## 1. 产品一句话

常驻 macOS 菜单栏的轻量效率工具，两大核心：**截图标注** + **剪贴板历史**。代号 **SnapBoard**（正式名待定）。

完整需求见 `需求文档.md`（只读，视为权威来源）。

---

## 2. 技术栈（不可擅自更改）

| 项 | 决策 |
|---|---|
| 语言 / UI | **Swift + SwiftUI**（原生，不引入跨平台框架） |
| 分发 | **Mac App Store** → 强制 **App Sandbox** |
| 最低系统 | **macOS 14 Sonoma**（ADR-002；可用 SCScreenshotManager 等新 API） |
| 运行形态 | 菜单栏 App（`LSUIElement`，默认无 Dock 图标，可在设置切换） |

---

## 3. 沙盒铁律（最高优先级，违反 = 上不了架）

> 这是本项目最容易被遗忘、且代价最高的约束。写任何系统能力前先对照本节。

- **全局快捷键**：用 `RegisterEventHotKey`（Carbon），沙盒可用。不要用需要辅助功能权限的全局监听。
- **截图捕获**：用 **ScreenCaptureKit**，需用户授权"屏幕录制"权限。不要用已废弃的 `CGWindowListCreateImage` 路径作为主方案。
- **剪贴板监听**：`NSPasteboard` **没有系统事件回调**，只能定时轮询 `changeCount`。轮询绝不能阻塞主线程。
- **开机自启动**：用 `SMAppService`（不要用老的 login item API）。
- **OCR**：用 **Vision** 框架，本地离线完成，**绝不联网**。
- **文件访问**：沙盒下保存/引用用户文件必须走"用户选择目录"或 **security-scoped bookmark**，不能硬编码任意路径。
- **明确不做**：自动滚动长截图（需模拟系统事件/辅助功能，与沙盒冲突）。
- **自动粘贴**：需辅助功能权限，可行性 + 审核风险未定，**默认不实现**，除非有 ADR 明确拍板。

---

## 4. 隐私铁律

- 所有数据**本地存储**，**绝不联网上传**（含 OCR、剪贴板、截图）。
- 不得加入任何遥测 / 埋点 / 网络请求，除非有 ADR 明确批准。

---

## 4.5 开发期运行方式（屏幕录制权限的坑，务必遵守）

截图依赖"屏幕录制"权限，开发期极易反复弹授权框。已定方案（不要回退）：

- **签名**：工程用 Automatic 签名 + 开发者本人 Apple ID 个人团队（`DEVELOPMENT_TEAM` 已写入），保证代码签名身份稳定，TCC 授权可跨重编译保留。
- **关闭 debug dylib**：`ENABLE_DEBUG_DYLIB = NO`（否则真实运行体与被授权体不一致）。
- **关闭调试器**：scheme 的 Run 已取消 "Debug executable"（调试器挂载会使签名被判篡改 → 反复要权限）。副作用：Xcode 控制台无日志、断点不停。
- **推荐运行方式**：构建后安装到 `/Applications` 独立运行，而非从 Xcode/DerivedData 直接跑：
  ```
  xcodebuild -project SnapBoard.xcodeproj -scheme SnapBoard -configuration Debug \
    -derivedDataPath ./build -allowProvisioningUpdates build
  killall SnapBoard; rm -rf /Applications/SnapBoard.app
  cp -R ./build/Build/Products/Debug/SnapBoard.app /Applications/
  open /Applications/SnapBoard.app
  ```
- 权限异常时可 `tccutil reset ScreenCapture com.snapboard.SnapBoard` 清除后重新授权一次。

## 5. 编码规范

- 命名遵循 Swift API Design Guidelines（类型 UpperCamelCase，成员 lowerCamelCase）。
- 架构倾向 MVVM：View（SwiftUI）/ ViewModel（`@Observable` 或 `ObservableObject`）/ Service（系统能力封装）。
- 系统能力（截图、剪贴板、快捷键、OCR、存储）一律封装成独立 Service，**不要把系统 API 直接写进 View**。
- 设置项统一走 `UserDefaults`（见 design）。
- 界面文案**优先简体中文**，预留 `Localizable`，英文待确认（见待确认 #7）。
- 不写无意义的注释；注释只解释"为什么"，不复述"做了什么"。
- 性能红线：截图唤起 < 200ms，剪贴板面板唤起 < 150ms。

---

## 6. 待确认清单（动手前如遇到，先标记、不要擅自拍板）

来自需求文档 §10，这些点**没定论前不要写死实现**，需要时在 ADR 里记录决定：

2. 剪贴板"自动粘贴"是否做（沙盒 + 审核风险）。
3. 密码类内容是否自动忽略。
4. 历史条数上限。
5. 截图保存格式（PNG / PNG+JPG）。
6. 富文本是否保留格式还是降级纯文本。
7. 是否需要英文本地化。
8. 正式名称 / 图标风格。

### 已拍板（不要再改，依据见 docs/adr 或 design）
- **最低系统版本**：macOS 14 Sonoma（ADR-002）。
- **剪贴板存储**：SQLite（ADR-001）。
- **截图 `Enter` 默认行为**：直接复制到剪贴板并结束截图。

---

## 7. 明确不做（本期范围外）

自动滚动长截图、云同步 / 多设备同步、分享到第三方、视频 / GIF 录制。
