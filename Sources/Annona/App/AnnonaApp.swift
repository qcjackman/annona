import SwiftUI
import AppKit
import ServiceManagement

// MARK: - App

@main
struct AnnonaApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // 菜单栏图标与弹出面板由 StatusBarController 用 NSStatusItem + NSPopover 实现。
        //
        // 不用 `MenuBarExtra`：它的窗口高度在首次显示后就定死，
        // 面板内容变化（展开省份浮层、进入详情页）时窗口不会跟着变，
        // 结果是底部空白或被迫滚动。
        // 设置页也在这个 popover 内切换（见 PanelRoot），不再另开 NSWindow。
        // 这里保留一个空 Settings scene：SwiftUI App 至少要有一个 Scene。
        Settings {
            EmptyView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 彩票开奖接口只读探针：真实拉取两个官方接口，不写缓存、不比对
        if CommandLine.arguments.contains("--probe-lottery") {
            Task { await LotteryState.probe() }
            return
        }
        // 更新链路只读探针：下载 + 哈希 + 解压 + 版本/签名校验，但不安装
        if CommandLine.arguments.contains("--probe-update") {
            Task { await UpdateInstaller.probe() }
            return
        }
        // 安装演练：在临时目录用真实包跑完整替换 + 备份，不碰 /Applications
        if CommandLine.arguments.contains("--probe-install") {
            Task { await UpdateInstaller.probeInstall() }
            return
        }
        // CLI 探针：Annona --probe，跑完即退出
        // --probe-fallback 只跑备源，用于验证主源挂掉时的补位能力
        if CommandLine.arguments.contains("--probe")
            || CommandLine.arguments.contains("--probe-fallback")
            || CommandLine.arguments.contains("--probe-calendar") {
            Task { await Probe.run() }
            return
        }
        // 离屏渲染面板，用于 UI 自查（不需要点菜单栏）
        if CommandLine.arguments.contains("--render-panel") {
            Task { @MainActor in
                AppState.shared.startRotation()
                await AppState.shared.refresh()
                try? await Task.sleep(for: .seconds(0.8))
                let q92 = AppState.shared.quote(.fuel92)
                print("渲染前：quotes 数量=\(AppState.shared.quotes.count) fuel92=\(q92.value.map { String(format: "%.2f", $0) } ?? "nil") state=\(q92.state.rawValue)")
                PanelRenderer.render()
                PanelRenderer.renderDetail(.fuel92, to: "/tmp/annona-detail-fuel.png")
                PanelRenderer.renderDetail(.fuelEvent, to: "/tmp/annona-detail-event.png")
                PanelRenderer.renderProvincePicker(to: "/tmp/annona-province.png")
                AppState.shared.showingNationRank = true
                try? await Task.sleep(for: .seconds(0.3))
                PanelRenderer.renderNationRank(to: "/tmp/annona-rank.png")
                AppState.shared.nationMetric = .fuel95
                try? await Task.sleep(for: .seconds(0.3))
                PanelRenderer.renderNationRank(to: "/tmp/annona-rank95.png")
                AppState.shared.showingNationRank = false
                await UpdateChecker.shared.check()
                print("更新检查结果：\(UpdateChecker.shared.status.text)")
                AppState.shared.showingSettings = true
                try? await Task.sleep(for: .seconds(0.3))
                print("设置页渲染前：fuel92=\(AppState.shared.quote(.fuel92).value.map { String(format: "%.2f", $0) } ?? "nil") tank=\(AppState.shared.tankCapacity) cons=\(AppState.shared.fuelConsumption)")
                PanelRenderer.renderSettings(to: "/tmp/annona-settings.png")
                PanelRenderer.renderSettingsData(to: "/tmp/annona-settings-data.png")
                AppState.shared.showingSettings = false

                // 彩票页：先拉一次真实开奖，离屏渲染时不会再触发额外请求
                await LotteryState.shared.refresh(force: true)
                try? await Task.sleep(for: .seconds(0.3))
                PanelRenderer.renderLottery(to: "/tmp/annona-lottery.png")
                exit(0)
            }
            return
        }
        // 离屏渲染最近 100 期页面，用于检查长列表首屏与列宽
        if CommandLine.arguments.contains("--render-lottery-history") {
            Task { @MainActor in
                await LotteryState.shared.loadHistory(for: .ssq, force: true)
                PanelRenderer.renderLotteryHistory(game: .ssq, to: "/tmp/annona-lottery-history.png")
                exit(0)
            }
            return
        }
        // 自检：读取开机启动状态（不修改系统设置）
        if CommandLine.arguments.contains("--test-login") {
            Task { @MainActor in
                let launcher = LaunchAtLogin.shared
                print("开机启动：enabled=\(launcher.isEnabled) status=\(SMAppService.mainApp.status.rawValue)")
                if let msg = launcher.message { print("提示：\(msg)") }

                if CommandLine.arguments.contains("--do-register") {
                    do {
                        try SMAppService.mainApp.register()
                        print("register() 成功，随后状态：\(SMAppService.mainApp.status.rawValue)")
                    } catch {
                        print("register() 失败：\(error.localizedDescription)")
                    }
                    do {
                        try SMAppService.mainApp.unregister()
                        print("unregister() 完成，恢复状态：\(SMAppService.mainApp.status.rawValue)")
                    } catch {
                        print("unregister() 失败：\(error.localizedDescription)")
                    }
                }
                exit(0)
            }
            return
        }

        // 自检：程序化打开彩票分页，验证面板高度随内容自适应
        if CommandLine.arguments.contains("--show-lottery") {
            NSApp.setActivationPolicy(.accessory)
            statusBar = StatusBarController(state: AppState.shared)
            Task { @MainActor in
                AppState.shared.showingLottery = true
                statusBar?.debugShow()
                try? await Task.sleep(for: .seconds(0.8))
                if let size = statusBar?.debugWindowSize {
                    print("彩票页窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                } else {
                    print("彩票页窗口未创建")
                }
                if !CommandLine.arguments.contains("--hold") { exit(0) }
            }
            return
        }

        // 自检：程序化打开设置窗口，验证它真能出来
        if CommandLine.arguments.contains("--show-settings") {
            Task { @MainActor in
                AppState.shared.showingSettings = true
                try? await Task.sleep(for: .seconds(0.6))
                print("设置页已打开（面板内）：showingSettings=\(AppState.shared.showingSettings)")
                if !CommandLine.arguments.contains("--hold") { exit(0) }
            }
            return
        }

        // 自检：程序化打开弹层并打印真实窗口尺寸，验证高度是否随内容自适应
        if CommandLine.arguments.contains("--show-panel") {
            NSApp.setActivationPolicy(.accessory)
            statusBar = StatusBarController(state: AppState.shared)
            Task { @MainActor in
                AppState.shared.startRotation()
                await AppState.shared.refresh()
                try? await Task.sleep(for: .seconds(0.6))
                statusBar?.debugShow()
                try? await Task.sleep(for: .seconds(1.2))
                if let size = statusBar?.debugWindowSize {
                    print("面板窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                } else {
                    print("面板窗口未创建")
                }

                // 进入详情页，看窗口是否跟着变高
                AppState.shared.selectedMetric = .fuel92
                try? await Task.sleep(for: .seconds(1.2))
                if let size = statusBar?.debugWindowSize {
                    print("详情页窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                }

                // 设置页（面板内），高度应随内容变化
                AppState.shared.selectedMetric = nil
                try? await Task.sleep(for: .seconds(0.5))
                AppState.shared.showingSettings = true
                try? await Task.sleep(for: .seconds(1.0))
                if let size = statusBar?.debugWindowSize {
                    print("设置页窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                }
                AppState.shared.showingSettings = false
                try? await Task.sleep(for: .seconds(0.5))

                // 展开省份浮层，高度应保持不变
                try? await Task.sleep(for: .seconds(0.6))
                if let size = statusBar?.debugWindowSize {
                    print("回到面板窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                }
                if !CommandLine.arguments.contains("--hold") { exit(0) }
            }
            return
        }
        // 自检：只打印启动时恢复的菜单栏配置，不联网、不写业务数据
        if CommandLine.arguments.contains("--dump-menu-config") {
            Task { @MainActor in
                let state = AppState.shared
                print("menuBarDisplayMode = \(state.menuBarDisplayMode.rawValue)")
                print("pinnedIDs = \(state.pinnedIDs.map(\.rawValue).joined(separator: ","))")
                print("rotationInterval = \(state.rotationInterval)")
                exit(0)
            }
            return
        }
        // 自检：验证「启动即拉数据」是否生效，打印菜单栏最终文案
        if CommandLine.arguments.contains("--dump-label") {
            Task { @MainActor in
                AppState.shared.startRotation()
                await AppState.shared.refresh()
                try? await Task.sleep(for: .seconds(1))
                print("LABEL[0] = \(AppState.shared.labelText)")
                AppState.shared.nextPinned()
                print("LABEL[1] = \(AppState.shared.labelText)")
                AppState.shared.nextPinned()
                print("LABEL[2] = \(AppState.shared.labelText)")
                print("hasMockData = \(AppState.shared.hasMockData)  (true 才会显示「含演示数据」)")
                if let scr = NSScreen.main {
                    print("屏幕 visibleFrame = \(scr.visibleFrame)")
                    print("屏幕 frame        = \(scr.frame)")
                } else {
                    print("NSScreen.main = nil")
                }
                print("detailHeight 计算值 = \(min(Tokens.Size.detailMaxHeight, (NSScreen.main?.visibleFrame.height ?? 800) - 120))")
                print("panelMaxHeight = \(Tokens.Size.panelMaxHeight), detailMaxHeight = \(Tokens.Size.detailMaxHeight)")
                print("--- 全部可见指标 ---")
                for id in AppState.shared.visibleMetricIDs {
                    let q = AppState.shared.quote(id)
                    let spec = MetricCatalog.spec(id)
                    let v = q.value.map { String(format: "%.\(spec.decimals)f", $0) } ?? "nil"
                    let note = q.note.map { "\tnote=\($0)" } ?? ""
                    let series = q.series.isEmpty ? "" : "\tseries=\(q.series.count)(\(q.seriesLabel ?? "-"))"
                    let source = q.sourceOverride ?? spec.sourceName
                    let dataDate = QuoteFormatter.dataTimeLabel(q)
                    print("  \(spec.displayName)\t\(v)\tmock=\(q.isMock)\t\(source)\t\(dataDate)\(note)\(series)")
                }
                print("--- 油价涨跌（数据源直接给出）---")
                for id in [MetricID.fuel92, .fuel95, .fuel98, .diesel0] {
                    let q = AppState.shared.quote(id)
                    let spec = MetricCatalog.spec(id)
                    let v = q.value.map { String(format: "%.2f", $0) } ?? "nil"
                    let d = q.change.map { String(format: "%+.2f", $0) } ?? "nil"
                    print("  \(spec.displayName)\t\(v)\tΔ\(d)\t\(q.state.rawValue)\t\(q.sourceOverride ?? spec.sourceName)")
                }
                exit(0)
            }
            return
        }
        // 菜单栏常驻：不占 Dock。Info.plist 里 LSUIElement 已设，这里兜底。
        NSApp.setActivationPolicy(.accessory)

        // 自建状态栏项（替代 MenuBarExtra，见 StatusBarController 里的说明）
        statusBar = StatusBarController(state: AppState.shared)

        // 上次更新留下的回滚副本，确认新版本已正常启动后才清理
        UpdateInstaller.cleanupBackupIfNeeded()

        // 彩票：启动拉一次近期开奖，之后按开奖窗口节奏增量比对追号
        Task { await LotteryState.shared.refreshIfNeeded() }
        LotteryState.shared.startAutoCheck()

        // 同步通知授权状态（用户可能在系统设置里改过）
        Task { await NotificationManager.shared.refreshAuthorizationStatus() }

        // 关键：启动就拉一次数据并开始轮播。
        // 否则菜单栏要等用户第一次点开面板才有内容（会先显示一个空占位）。
        Task { @MainActor in
            AppState.shared.startRotation()
            await AppState.shared.refresh()

            // 更新检查排在首屏数据刷新之后，再留 3 秒缓冲，
            // 避免和用户最关心的油价刷新抢网络；开关关闭时这里会直接返回。
            try? await Task.sleep(for: .seconds(3))
            await UpdateChecker.shared.checkOnLaunchIfEnabled()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
