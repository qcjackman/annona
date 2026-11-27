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
        // 设置窗口由 SettingsWindowController 自己建（原因见那个文件）。
        // 这里保留一个空 Settings scene：SwiftUI App 至少要有一个 Scene。
        Settings {
            EmptyView()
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
                AppState.shared.showingNationRank = false
                await UpdateChecker.shared.check()
                print("更新检查结果：\(UpdateChecker.shared.status.text)")
                PanelRenderer.renderAboutSettings(to: "/tmp/annona-about.png")
                PanelRenderer.renderSettings(to: "/tmp/annona-settings.png")
                exit(0)
            }
            return
        }
        // 自检：程序化打开设置窗口，验证它真能出来
        if CommandLine.arguments.contains("--show-settings") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.4))
                SettingsWindowController.shared.show()
                try? await Task.sleep(for: .seconds(0.8))
                print("设置窗口：\(SettingsWindowController.shared.debugState)")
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

        // 每天最多一次的更新检查（开关在「关于」里）
        Task { await UpdateChecker.shared.autoCheckIfNeeded() }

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
    @ObservedObject private var updater = UpdateChecker.shared

    var body: some View {
        TabView {
            general.tabItem { Text("通用") }
            pinned.tabItem { Text("菜单栏") }
            AboutSettings().tabItem { Text("关于") }
        }
        .frame(width: 480, height: 520)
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
                // Form 会给 TextField 自带一个 label 位；HStack 里再写 label 就会重复，
                // 表现为「50  50 升」。所以 placeholder 留空 + labelsHidden。
                HStack {
                    Text("油箱容量")
                    Spacer()
                    TextField("", value: $state.tankCapacity, format: .number)
                        .labelsHidden()
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("升").foregroundStyle(.secondary)
                }
                HStack {
                    Text("百公里油耗")
                    Spacer()
                    TextField("", value: $state.fuelConsumption, format: .number)
                        .labelsHidden()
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

            Section("数据源") {
                Text("油价与调价日历均来自「搜油价」，价格已与各省发改委公告逐项核对。")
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
                Text("目前固定为 92#。多标号轮播在后续版本提供。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

}

struct AboutSettings: View {
    @ObservedObject private var updater = UpdateChecker.shared

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: 28, weight: .regular))
                        .foregroundStyle(Tokens.bannerText)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppInfo.displayName)
                            .font(.system(size: 15, weight: .semibold))
                        Text(AppInfo.versionWithBuild)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text(AppInfo.tagline)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("软件更新") {
                Toggle("自动检查更新（每天一次）", isOn: $updater.autoCheck)

                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(updater.status.text)
                            .font(.callout)
                            .foregroundStyle(statusColor)
                        if let last = updater.lastCheckedAt {
                            Text("上次检查 " + Self.stamp(last))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    Button(updater.status == .checking ? "检查中…" : "检查更新") {
                        Task { await updater.check() }
                    }
                    .disabled(updater.status == .checking)
                }

                if case .available(let version, let url) = updater.status {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("下载 \(version)", systemImage: "arrow.down.circle")
                    }
                }
            }

            Section("链接") {
                linkRow("GitHub 仓库", AppInfo.repoURL)
                linkRow("问题反馈", AppInfo.issuesURL)
                linkRow("数据来源 · \(AppInfo.dataSourceName)", AppInfo.dataSourceURL)
            }

            Section {
                HStack {
                    Text("许可证")
                    Spacer()
                    Text(AppInfo.license)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("退出 \(AppInfo.displayName)") {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var statusColor: Color {
        switch updater.status {
        case .available:            return .orange
        case .failed, .notPublished: return .secondary
        case .upToDate:             return .green
        default:                    return .primary
        }
    }

    private func linkRow(_ title: String, _ url: URL?) -> some View {
        Button {
            if let url { NSWorkspace.shared.open(url) }
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }
}
