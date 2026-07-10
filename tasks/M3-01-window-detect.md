# M3-01 智能窗口识别

- **状态**：☑ 已验收通过（在 M1-02 阶段提前实现，2026-06-12 修复悬停不生效问题后验收）｜ **里程碑**：原 M3（P2）｜ **涉及需求**：S-06
- **依赖**：M1-02

## 范围
- [x] 选区时悬停高亮可一键捕获的窗口区域（S-06）
  - 实现：`ScreenCaptureService.capture()` 返回可见窗口列表（前→后），`CaptureCanvasView` 将窗口 CG 全局坐标转换为本显示器视图坐标，悬停高亮、单击选中。
  - 单击 = 选中悬停窗口；拖拽 = 手动框选（以移动距离 >3pt 区分）。

> 备注：当前用 `SCShareableContent.windows` 顺序近似 z-order；如遇重叠窗口选取不准，后续可改用更精确的层级信息。
>
> 修复记录（2026-06-12）：悬停高亮最初不生效，根因是 `NSTrackingArea` 未被可靠安装、鼠标移动事件未触发。修复方式：在 `CaptureCanvasView.viewDidMoveToWindow()` 中主动 `updateTrackingAreas()` 并设置 `window.acceptsMouseMovedEvents = true`。
