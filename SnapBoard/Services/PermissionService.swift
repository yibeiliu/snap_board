import Foundation
import CoreGraphics
import ServiceManagement

/// 权限与系统集成服务：屏幕录制权限、开机自启动。
/// 屏幕录制经 ScreenCaptureKit 使用，沙盒下需用户授权（见 AGENTS.md §3）。
final class PermissionService {

    /// 是否已获得屏幕录制权限（不弹窗，仅查询）。
    var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// 请求屏幕录制权限（首次会触发系统弹窗 / 跳转设置）。
    @discardableResult
    func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// 开机自启动状态。基于 SMAppService（macOS 13+）。
    var isLoginItemEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLoginItem(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("[SnapBoard] 开机自启动切换失败: \(error.localizedDescription)")
        }
    }
}
