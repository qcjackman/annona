import AppKit
import SwiftUI

extension Notification.Name {
    /// 请求关闭菜单栏弹层（打开设置前调用，避免两个窗口叠在一起）
    static let closePanelPopover = Notification.Name("Annona.closePanelPopover")
}

/// 设置窗口，自己管。
///
/// ## 为什么不用 SwiftUI 的 `Settings` scene
///
/// 常规做法是 `NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)`，
/// 但那要求 App 里存在一个能响应它的 responder chain 上的对象。
///
/// 本 App 的情况是：
/// - `LSUIElement = true`，没有主窗口，`NSApp.mainWindow` 恒为 nil
/// - 面板内容挂在 `NSPopover` 的 `NSHostingController` 里，不在 App 的 scene 层级中
///
/// 结果就是 `sendAction` 沿着响应链一路走到头也找不到处理者，返回 `false`，
/// 表现正是「点设置按钮没反应」。
///
/// 自己持有 `NSWindow` 就没有这个问题：窗口什么时候建、放哪、多大，全在手里。
@MainActor
final class SettingsWindowController {

    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show() {
        // accessory 应用必须先激活，否则窗口会出现在别的 App 后面
        NSApp.activate(ignoringOtherApps: true)

        if window == nil {
            let root = SettingsView()
                .environmentObject(AppState.shared)
            let hosting = NSHostingController(rootView: root)

            let w = NSWindow(contentViewController: hosting)
            w.title = "Annona 设置"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.titlebarAppearsTransparent = false
            w.isReleasedWhenClosed = false    // 关掉不销毁，下次还能直接复用
            w.center()
            window = w
        }

        // 先收起菜单栏弹层，否则设置窗口会盖在它上面，看着像两个面板打架
        NotificationCenter.default.post(name: .closePanelPopover, object: nil)

        window?.makeKeyAndOrderFront(nil)
    }

    /// 诊断用：窗口是否已创建、是否可见
    var debugState: String {
        guard let w = window else { return "未创建" }
        return "已创建 visible=\(w.isVisible) size=\(Int(w.frame.width))x\(Int(w.frame.height))"
    }
}
