# ADR-002：最低支持 macOS 版本

- **状态**：**已采纳**
- **日期**：2026-06-11

## 背景 / 问题
需求文档 §10 #1 留作待确认。截图必须用 ScreenCaptureKit：macOS 14 提供 `SCScreenshotManager.captureImage` 一步截图，代码简单稳定；macOS 13 只能用 SCStream 取单帧，复杂且难测。需定最低系统版本。

## 候选方案
- **macOS 14 Sonoma 起**：代码简洁稳定（新 API），仅排除停留在 2022 老系统的极少数用户。
- **macOS 13 Ventura 起**：多覆盖一档老系统，但开发复杂、隐藏 bug 风险高。

## 决定
**最低支持 macOS 14 Sonoma。** 以 2026 时间点，覆盖收益小于复杂度成本。

## 影响
- `MACOSX_DEPLOYMENT_TARGET = 14.0`。
- 截图用 `SCScreenshotManager`，无需 macOS 13 的 SCStream 兜底。
- 可放心使用 macOS 14+ 的 SwiftUI 新 API。
