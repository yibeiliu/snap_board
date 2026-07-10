import AppKit
import ScreenCaptureKit

/// 单个显示器的"冻结"截图结果。
struct DisplayCapture {
    let displayID: CGDirectDisplayID
    /// 全分辨率（像素）截图。
    let image: CGImage
    /// 该显示器在全局坐标系中的点尺寸 frame（NSScreen.frame）。
    let frame: CGRect
    /// 缩放（Retina）系数。
    let scale: CGFloat
}

/// 一个屏幕上窗口的几何信息，用于智能窗口识别（S-06）。
/// cgFrame 为 CoreGraphics 全局坐标（原点在主屏左上角，y 向下）。
struct CaptureWindow {
    let cgFrame: CGRect
}

/// 一次截屏的完整结果：各显示器画面 + 当前可见窗口列表（前→后顺序）。
struct CaptureResult {
    let displays: [DisplayCapture]
    let windows: [CaptureWindow]
}

/// 截屏服务：使用 ScreenCaptureKit 抓取各显示器的全屏图像（AGENTS.md §3）。
/// 最低系统 macOS 14，直接使用 `SCScreenshotManager`（ADR-002）。
@MainActor
final class ScreenCaptureService {

    func capture() async -> CaptureResult {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)

            var displays: [DisplayCapture] = []
            for display in content.displays {
                guard let screen = Self.nsScreen(for: display.displayID) else { continue }
                let scale = screen.backingScaleFactor

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.width = Int(CGFloat(display.width) * scale)
                config.height = Int(CGFloat(display.height) * scale)
                config.showsCursor = false

                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: config)

                displays.append(DisplayCapture(displayID: display.displayID,
                                               image: image,
                                               frame: screen.frame,
                                               scale: scale))
            }

            // 可见窗口：改用 CGWindowList 采集，保证稳定的前→后 z-order。
            // （SCShareableContent.windows 的顺序不保证 z-order，会导致单击选窗口偶发选错。）
            let windows = Self.onScreenWindowsFrontToBack()

            return CaptureResult(displays: displays, windows: windows)
        } catch {
            NSLog("[SnapBoard] 截屏失败（可能未授予屏幕录制权限）: \(error.localizedDescription)")
            return CaptureResult(displays: [], windows: [])
        }
    }

    /// 通过 CGWindowList 采集当前屏上的正常应用窗口，返回稳定的前→后 z-order。
    /// 过滤：仅 layer==0 的普通窗口、排除自身进程、过小窗口。cgFrame 为 CG 全局坐标（左上原点）。
    static func onScreenWindowsFrontToBack() -> [CaptureWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        return list.compactMap { info -> CaptureWindow? in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { return nil }
            if let pid = info[kCGWindowOwnerPID as String] as? Int, pid == ownPID { return nil }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { return nil }
            guard rect.width > 40, rect.height > 40 else { return nil }
            return CaptureWindow(cgFrame: rect)
        }
    }

    static func nsScreen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            return (screen.deviceDescription[key] as? NSNumber)?.uint32Value == displayID
        }
    }
}
