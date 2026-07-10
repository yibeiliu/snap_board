# M2-03 OCR 文字识别

- **状态**：✅ 已完成（已验收）｜ **里程碑**：M2 ｜ **涉及需求**：O-04
- **依赖**：M1-02 ｜ **先读**：`AGENTS.md` §3/§4（Vision，本地离线，不联网）、`docs/design.md` §2 OCRService

## 范围
- [x] `OCRService`：Vision 框架（`VNRecognizeTextRequest`，accurate + 语言校正），输入截图区域 CGImage → 识别文字（中文简繁 + 英文），异步、后台线程
- [x] 结果可一键复制：截图工具栏「文字识别」按钮 → 自动复制到剪贴板 + 弹出结果窗口（可选中、可滚动、可再次复制）

## 实现说明
- 文件：`SnapBoard/Services/OCRService.swift`、`SnapBoard/Features/OCR/OCRResultWindow.swift`。
- 流程：工具栏 `onOCR` → `CaptureCanvasView.finishOCR()` 裁出选区原始像素（不含标注）→ `CaptureController.finish(ocr:)` 收起覆盖层 → 异步识别 → 复制 + 结果窗口。
- 隐私：纯本地 Vision，不联网（符合 AGENTS.md 铁律）。

## 验收
- [x] 截图含文字的区域，点「文字识别」，能识别中英文并自动复制
- [x] 结果窗口可选中复制、滚动；无文字时提示「未识别到文字」
