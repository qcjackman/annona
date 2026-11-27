import SwiftUI
import AppKit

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
        Settings {
            SettingsView()
                .environmentObject(AppState.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // CLI 探针：Annona --probe，跑完即退出
        if CommandLine.arguments.contains("--probe") {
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
                exit(0)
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

                // 展开省份浮层，高度应保持不变
                AppState.shared.selectedMetric = nil
                try? await Task.sleep(for: .seconds(0.6))
                if let size = statusBar?.debugWindowSize {
                    print("回到面板窗口尺寸 = \(Int(size.width)) x \(Int(size.height)) pt")
                }
                if !CommandLine.arguments.contains("--hold") { exit(0) }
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
                    print("  \(spec.displayName)\t\(v)\tmock=\(q.isMock)\t\(spec.sourceName)\(note)\(series)")
                }
                print("--- 油价涨跌（基线比对结果）---")
                for id in [MetricID.fuel92, .fuel95, .fuel98, .diesel0] {
                    let q = AppState.shared.quote(id)
                    let spec = MetricCatalog.spec(id)
                    let v = q.value.map { String(format: "%.2f", $0) } ?? "nil"
                    let d = q.change.map { String(format: "%+.2f", $0) } ?? "nil"
                    print("  \(spec.displayName)\t\(v)\tΔ\(d)\t\(q.state.rawValue)\t\(spec.sourceName)")
                }
                exit(0)
            }
            return
        }
        // 菜单栏常驻：不占 Dock。Info.plist 里 LSUIElement 已设，这里兜底。
        NSApp.setActivationPolicy(.accessory)

        // 自建状态栏项（替代 MenuBarExtra，见 StatusBarController 里的说明）
        statusBar = StatusBarController(state: AppState.shared)

        // 关键：启动就拉一次数据并开始轮播。
        // 否则菜单栏要等用户第一次点开面板才有内容（会先显示一个空占位）。
        Task { @MainActor in
            AppState.shared.startRotation()
            await AppState.shared.refresh()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        TabView {
            general.tabItem { Text("通用") }
            pinned.tabItem { Text("菜单栏") }
            about.tabItem { Text("关于") }
        }
        .frame(width: 460, height: 320)
    }

    private var general: some View {
        Form {
            Picker("省份", selection: $state.province) {
                ForEach(Province.regions) { region in
                    Section(region.name) {
                        ForEach(region.provinces, id: \.self) { p in
                            Text(p).tag(p)
                        }
                    }
                }
            }
            .onChange(of: state.province) { _, _ in
                Task { await state.refresh(force: true) }
            }

            Section("我的车") {
                HStack {
                    Text("油箱容量")
                    Spacer()
                    TextField("50", value: $state.tankCapacity, format: .number)
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("升").foregroundStyle(.secondary)
                }
                HStack {
                    Text("百公里油耗")
                    Spacer()
                    TextField("7.5", value: $state.fuelConsumption, format: .number)
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("升 / 100km").foregroundStyle(.secondary)
                }
                Text("用于详情页的「加满一箱」「每公里油费」测算，不联网、不上传。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("刷新") {
                Text("面板每次打开都会强制刷新一次，不受缓存有效期限制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("立即刷新") {
                    Task { await state.refresh(force: true) }
                }
            }

            Section("指标") {
                Button("恢复默认指标组合") {
                    state.visibleMetricIDs = MetricCatalog.defaultVisible
                }
            }

            Section("数据源") {
                Text("油价来自「搜油价」（robots 允许抓取），价格与各省发改委公告逐项核对一致；调价日历同源。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var pinned: some View {
        Form {
            Section("轮播") {
                Picker("切换间隔", selection: $state.rotationInterval) {
                    Text("2 秒").tag(TimeInterval(2))
                    Text("4 秒").tag(TimeInterval(4))
                    Text("8 秒").tag(TimeInterval(8))
                }
                Text("菜单栏最多固定 3 个指标。只有 1 个时不会轮播。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("已固定") {
                ForEach(state.pinnedIDs) { id in
                    Text(MetricCatalog.spec(id).displayName)
                }
                Text("W2 会支持拖拽调整顺序与增删。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var about: some View {
        VStack(spacing: 10) {
            Text("Annona")
                .font(.system(size: 22, weight: .medium))
            Text("每天扫一眼生活行情")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("拉丁语 *annona*：古罗马的粮价管理体系。\n专设 praefectus annonae 掌管罗马城的粮食供应与价格稳定。")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            Divider().padding(.vertical, 6)
            Text("开源 · Apache-2.0 · 数据仅供参考，不构成投资建议")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Button("退出 Annona") {
                NSApp.terminate(nil)
            }
            .padding(.top, 10)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
