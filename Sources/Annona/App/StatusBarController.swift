import AppKit
import SwiftUI
import Combine

/// 菜单栏图标 + 弹出面板。
///
/// ## 为什么不用 `MenuBarExtra`
///
/// `MenuBarExtra(.window)` 的窗口高度在**首次显示时就定死了**，之后 SwiftUI 内容变高变矮，
/// 窗口都不会跟着调整。直接后果：
///
/// - 面板底部出现一大片空白（按最高状态算的高度）
/// - 详情页内容比首次高度高时，`ScrollView` 就开始滚——而「一屏看完」是硬需求
///
/// 换成 `NSStatusItem` + `NSPopover` 后，高度由 `NSHostingController.preferredContentSize`
/// 驱动，SwiftUI 内容一变，弹层尺寸立刻跟着变。
///
/// 方案文档里原本就写了「V1.1 必须换成 NSStatusItem + NSPanel」，
/// 当时的理由是彩色双段标题和快捷键唤起，现在多了一个更硬的理由：**高度可控**。
@MainActor
final class StatusBarController: NSObject {

    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let state: AppState
    private var cancellable: AnyCancellable?

    init(state: AppState) {
        self.state = state
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureButton()
        configurePopover()
        observeLabel()
        observeCloseRequest()
    }

    private func observeCloseRequest() {
        NotificationCenter.default.addObserver(
            forName: .closePanelPopover,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.popover.performClose(nil)
            }
        }
    }

    // MARK: 菜单栏按钮

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        // 左键开面板，右键给一个退出入口（无 Dock 图标时必须有地方能关掉它）
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        updateLabel()
    }

    /// 只刷新文字，不重建按钮，避免菜单栏闪烁
    private func updateLabel() {
        statusItem.button?.title = state.labelText
    }

    /// 菜单栏文案依赖 quotes 与轮播下标（都不是 @Published 的独立属性），
    /// 所以在 objectWillChange 之后异步读一次计算值。
    private func observeLabel() {
        cancellable = state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // 下一轮 runloop 再读，此时 @Published 已经写入
                DispatchQueue.main.async { self?.updateLabel() }
            }
    }

    // MARK: 弹层

    private func configurePopover() {
        let root = PanelRoot()
            .environmentObject(state)

        let hosting = NSHostingController(rootView: root)
        // 关键：让 preferredContentSize 跟着 SwiftUI 内容走，弹层高度才会自适应
        hosting.sizingOptions = [.preferredContentSize]

        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = false
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    /// 诊断用：程序化打开弹层
    func debugShow() { showPopover() }

    /// 诊断用：当前弹层窗口尺寸
    var debugWindowSize: CGSize? {
        popover.contentViewController?.view.window?.frame.size
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "立即刷新", action: #selector(refreshNow), keyEquivalent: "r")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Annona", action: #selector(quit), keyEquivalent: "q")
            .target = self

        // 临时挂上菜单，点完立刻摘掉，否则左键也会弹菜单
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: 动作

    @objc private func refreshNow() {
        Task { await state.refresh(force: true) }
    }

    @objc private func openSettings() {
        popover.performClose(nil)
        SettingsWindowController.shared.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
