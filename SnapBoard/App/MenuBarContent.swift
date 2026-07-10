import SwiftUI

/// 菜单栏图标点击后展开的菜单内容（F-01）。
struct MenuBarContent: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        // 说明：截图/剪贴板/取色的快捷键由全局热键（HotKeyService）统一处理，且支持自定义，
        // 故此处不再挂静态 keyboardShortcut（否则会显示过期组合并与全局热键重复触发）。
        Button("截图（含取色）") { coordinator.triggerCapture() }
        Button("剪贴板历史") { coordinator.toggleClipboardHistory() }

        Divider()

        Button("设置…") { coordinator.openSettings() }
            .keyboardShortcut(",", modifiers: .command)
            
        Button("关于 SnapBoard") { coordinator.showAbout() }

        Divider()

        Button("退出") { coordinator.quit() }
            .keyboardShortcut("q", modifiers: .command)
    }
}
