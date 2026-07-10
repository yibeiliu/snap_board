import SwiftUI

/// 首次启动引导（F-03）：申请屏幕录制权限、可选开机自启动。
struct OnboardingView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    let onFinish: () -> Void

    @State private var screenGranted = false
    @State private var launchAtLogin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("欢迎使用 SnapBoard")
                    .font(.title2).bold()
                Text("一个常驻菜单栏的截图标注与剪贴板历史工具。")
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: screenGranted ? "checkmark.circle.fill" : "record.circle")
                        .font(.title3)
                        .foregroundStyle(screenGranted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("屏幕录制权限")
                        Text("截图功能需要此权限")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(screenGranted ? "已授权" : "去授权") {
                        coordinator.permissions.requestScreenRecordingPermission()
                        screenGranted = coordinator.permissions.hasScreenRecordingPermission
                    }
                    .disabled(screenGranted)
                }

                Toggle(isOn: $launchAtLogin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开机时自动启动")
                        Text("登录后自动在菜单栏运行")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: launchAtLogin) { _, newValue in
                    coordinator.permissions.setLoginItem(enabled: newValue)
                }
            }

            Spacer()

            HStack {
                Text("默认快捷键：截图 ⌘⇧A，剪贴板 ⌘⇧V")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("开始使用") { onFinish() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460, height: 360)
        .onAppear {
            screenGranted = coordinator.permissions.hasScreenRecordingPermission
            launchAtLogin = coordinator.permissions.isLoginItemEnabled
        }
    }
}
