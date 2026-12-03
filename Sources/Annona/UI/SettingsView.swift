import SwiftUI
import AppKit

/// 设置页。和详情页一样，**在面板内切换**，不另开窗口。
///
/// 之前是独立的 480×520 `NSWindow`，比主面板（340 宽）大一圈，视觉上像两个不同的 App。
/// 改成面板内的一页后，宽度、配色、行距都和主面板一致，切换时只有内容变、外壳不变。
enum SettingsPage {
    case root, data, menuBar, alerts, car, update, about

    var title: String {
        switch self {
        case .root:    return "设置"
        case .data:    return "数据与显示"
        case .menuBar: return "菜单栏"
        case .alerts:  return "提醒与启动"
        case .car:     return "我的车"
        case .update:  return "软件更新"
        case .about:   return "关于"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = UpdateChecker.shared
    @ObservedObject private var launch = LaunchAtLogin.shared
    @ObservedObject private var notifier = NotificationManager.shared
    @ObservedObject private var lottery = LotteryState.shared

    @State private var showProvincePicker = false
    @State private var page: SettingsPage

    init(page: SettingsPage = .root) {
        _page = State(initialValue: page)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar
            SafePanelContent(header: Tokens.Size.headerHeight) {
                VStack(alignment: .leading, spacing: 0) {
                    switch page {
                    case .root:    rootList
                    case .data:    dataPage
                    case .menuBar: menuBarSection
                    case .alerts:  alertsPage
                    case .car:     carSection
                    case .update:  updateSection
                    case .about:   aboutPage
                    }
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 12)
            }
        }
        .frame(width: Tokens.Size.panelWidth)
        .background(Tokens.window)
    }

    // MARK: 导航

    private var navBar: some View {
        HStack(spacing: 6) {
            Button {
                if page == .root {
                    state.showingSettings = false
                } else {
                    withAnimation(.easeOut(duration: 0.14)) { page = .root }
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text(page.title)
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Spacer()

            if page == .root {
                Text(AppInfo.versionWithBuild)
                    .font(Tokens.Font.microMono)
                    .foregroundStyle(Tokens.textTertiary)
            }
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    // MARK: 分类首页

    private var rootList: some View {
        VStack(alignment: .leading, spacing: 0) {
            categoryRow("数据与显示", icon: "list.bullet.rectangle",
                        summary: dataSummary, target: .data)
            separator
            categoryRow("菜单栏", icon: "menubar.rectangle",
                        summary: menuBarSummary, target: .menuBar)
            separator
            categoryRow("提醒与启动", icon: "bell",
                        summary: alertsSummary, target: .alerts)
            separator
            categoryRow("我的车", icon: "car",
                        summary: carSummary, target: .car)
            separator
            categoryRow("软件更新", icon: "arrow.down.circle",
                        summary: updater.status.text, target: .update)
            separator
            categoryRow("关于", icon: "info.circle",
                        summary: AppInfo.versionWithBuild, target: .about)
        }
    }

    private func categoryRow(_ title: String, icon: String, summary: String,
                             target: SettingsPage) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.14)) { page = target }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Tokens.textTertiary)
                    .frame(width: 16, alignment: .leading)

                Text(title)
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)

                Spacer(minLength: 6)

                Text(summary)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Tokens.textTertiary.opacity(0.7))
            }
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 子页

    private var dataPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            provinceSection
            separator
            metricsSection
            separator
            lotterySection
        }
    }

    private var alertsPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            launchSection
            separator
            notificationSection
        }
    }

    private var aboutPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            linkSection
            separator
            quitRow
        }
    }

    // MARK: 首页摘要

    private var dataSummary: String {
        "油价 \(state.visibleMetricIDs.count) 项 · 彩票 \(lottery.visibleGames.count) 种"
    }

    private var menuBarSummary: String {
        switch state.menuBarDisplayMode {
        case .logo:    return "Logo 图标"
        case .metrics: return "\(state.pinnedIDs.count) 项轮播"
        }
    }

    private var alertsSummary: String {
        "调价提醒 \(notifier.isEnabled ? "开" : "关") · 开机 \(launch.isEnabled ? "开" : "关")"
    }

    private var carSummary: String {
        String(format: "%.0f L · %.0f L/100km", state.tankCapacity, state.fuelConsumption)
    }

    private var separator: some View {
        Divider()
            .overlay(Tokens.hairline)
            // 10 处分隔线各收 2pt，总共省约 40pt，让设置页在 875pt 的屏幕上也能一屏放下
            .padding(.vertical, 8)
    }

    // MARK: 省份

    private var provinceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    showProvincePicker.toggle()
                }
            } label: {
                HStack {
                    Text("省份")
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer()
                    Text(state.province)
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textSecondary)
                    Image(systemName: showProvincePicker ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showProvincePicker {
                ProvincePicker(current: state.province) { picked in
                    withAnimation(.easeOut(duration: 0.14)) { showProvincePicker = false }
                    guard picked != state.province else { return }
                    state.province = picked
                    Task { await state.refresh(force: true) }
                }
                .padding(.top, 6)
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: 菜单栏（轮播 pin）

    /// 菜单栏显示形态：指标轮播，或只放一个单色 Logo。
    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("菜单栏显示")
                .font(Tokens.Font.body)
                .foregroundStyle(Tokens.textPrimary)

            Picker("", selection: $state.menuBarDisplayMode) {
                Text("指标轮播").tag(MenuBarDisplayMode.metrics)
                Text("Logo").tag(MenuBarDisplayMode.logo)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 200)
            .padding(.top, 4)

            if state.menuBarDisplayMode == .metrics {
                Text("选中多项时按间隔轮播，最多 3 项")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(MetricID.allCases) { id in
                        let active = state.pinnedIDs.contains(id)
                        Button {
                            togglePin(id)
                        } label: {
                            Text(Self.shortLabel(id))
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(active ? Tokens.bannerBG : Tokens.control)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(active ? Tokens.bannerBorder : .clear, lineWidth: 0.5)
                                )
                                .foregroundStyle(active ? Tokens.bannerText : Tokens.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 6) {
                    Text("轮播间隔")
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer(minLength: 6)
                    Picker("", selection: $state.rotationInterval) {
                        Text("2 秒").tag(TimeInterval(2))
                        Text("4 秒").tag(TimeInterval(4))
                        Text("8 秒").tag(TimeInterval(8))
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                .frame(height: 30)
                .padding(.top, 6)
            } else {
                Text("菜单栏只显示单色 Logo，点击仍可打开面板。")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 12)
            }
        }
    }

    private func togglePin(_ id: MetricID) {
        if state.pinnedIDs.contains(id) {
            // 至少保留一个 pin
            guard state.pinnedIDs.count > 1 else { return }
            state.pinnedIDs.removeAll { $0 == id }
        } else {
            state.pinnedIDs.append(id)
        }
    }

    private static func shortLabel(_ id: MetricID) -> String {
        switch id {
        case .fuel92:  return "92#"
        case .fuel95:  return "95#"
        case .fuel98:  return "98#"
        case .diesel0: return "0#"
        case .fuelEvent: return "调价"
        }
    }

    // MARK: 油价指标

    private var metricsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("油价指标")
            ForEach(MetricID.allCases) { id in
                HStack(spacing: 6) {
                    Text(MetricCatalog.spec(id).displayName)
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer(minLength: 6)
                    Toggle("", isOn: Binding(
                        get: { state.visibleMetricIDs.contains(id) },
                        set: { on in
                            if on {
                                if !state.visibleMetricIDs.contains(id) {
                                    state.visibleMetricIDs.append(id)
                                }
                            } else {
                                state.visibleMetricIDs.removeAll { $0 == id }
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
                .frame(height: 28)
            }
            Button("恢复默认指标") {
                state.visibleMetricIDs = MetricCatalog.defaultVisible
                state.pinnedIDs = [.fuel92]
            }
            .controlSize(.small)
            .padding(.top, 4)
        }
    }

    // MARK: 彩票彩种

    private var lotterySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("彩票彩种")
            ForEach(LotteryGame.allCases) { game in
                HStack(spacing: 6) {
                    Text(game.displayName)
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    Spacer(minLength: 6)
                    Toggle("", isOn: Binding(
                        get: { lottery.visibleGames.contains(game) },
                        set: { lottery.setVisible(game, $0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
                .frame(height: 28)
            }
            Text("关闭后首页与彩票页不再显示该彩种，自动比对和通知也会跳过。")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    // MARK: 开机启动

    private var launchSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("开机自动启动")
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    if let msg = launch.message {
                        Text(msg)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                Toggle("", isOn: Binding(
                    get: { launch.isEnabled },
                    set: { launch.set($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .frame(minHeight: 30)
        }
    }

    // MARK: 调价提醒

    private var notificationSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("调价日提醒")
                        .font(Tokens.Font.body)
                        .foregroundStyle(Tokens.textPrimary)
                    if notifier.isEnabled && !notifier.authorizationGranted {
                        Text("通知被拒，去系统设置 → 通知中允许")
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("调价生效当天提醒一次")
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                }
                Spacer(minLength: 6)
                Toggle("", isOn: $notifier.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .frame(minHeight: 30)
        }
    }

    // MARK: 我的车

    private var carSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            numberRow("油箱容量", value: clamped($state.tankCapacity, in: 1...200), unit: "升")
            numberRow("百公里油耗", value: clamped($state.fuelConsumption, in: 1...30), unit: "升 / 100km")

            // 把这些参数"用在哪"直接算给用户看。
            // 之前只在油品详情页显示，用户改了参数却不知道有没有生效。
            Text("用于「加满一箱」「每公里油费」测算，不联网。油箱 1–200 升、油耗 1–30 升。")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            if let preview = carPreview {
                Text(preview)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
        }
    }

    /// 「按北京 92# 8.02：加满 ¥521 · 每公里 ¥0.84」
    private var carPreview: String? {
        guard let price = state.quote(.fuel92).value, price > 0 else { return nil }
        let full = price * state.tankCapacity
        let perKm = price * state.fuelConsumption / 100
        return String(format: "按%@ 92# %.2f 元/升：加满 ¥%.0f · 每公里 ¥%.2f",
                      state.province, price, full, perKm)
    }

    /// 数值输入范围校验。TextField 允许输入任意数字（含 0、负数、超大值），
    /// 若不 clamp，「加满一箱」会算出 ¥0 或负数——违反边界规范 §6。
    /// 这里在写入时钳制到合理区间，非法输入立刻回弹到边界值。
    private func clamped(_ binding: Binding<Double>, in range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { binding.wrappedValue },
            set: { binding.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }
        )
    }

    private func numberRow(_ label: String, value: Binding<Double>, unit: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(Tokens.Font.body)
                .foregroundStyle(Tokens.textPrimary)
            Spacer(minLength: 6)
            TextField("", value: value, format: .number)
                .textFieldStyle(.plain)
                .font(Tokens.Font.value)
                .foregroundStyle(Tokens.textPrimary)
                .multilineTextAlignment(.trailing)
                .frame(width: 52)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Tokens.control, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(unit)
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .frame(width: 62, alignment: .leading)
        }
        .frame(height: 30)
    }

    // MARK: 软件更新

    private var updateSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("启动时自动检查")
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer()
                Toggle("", isOn: $updater.autoCheck)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .frame(height: 30)

            HStack(spacing: 6) {
                Text("发现新版自动安装")
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer()
                Toggle("", isOn: $updater.autoInstall)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .frame(height: 30)

            Text("自动安装会校验 GitHub 资产的 sha256、包内版本与签名，完成后自动重启。")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(updater.status.text)
                        .font(Tokens.Font.micro)
                        .foregroundStyle(statusColor)
                    if let last = updater.lastCheckedAt {
                        Text("上次检查 " + Self.stamp(last))
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                }
                Spacer(minLength: 6)
                Button(updater.status == .checking ? "检查中…" : "检查更新") {
                    Task { await updater.check() }
                }
                .controlSize(.small)
                .disabled(updater.status.isBusy)
            }
            .frame(minHeight: 30)

            switch updater.status {
            case .available(let version, let url):
                actionRow(title: "安装 \(version)", systemImage: "arrow.down.circle") {
                    Task { await updater.install() }
                } pageURL: { url }

            case .needsRestart:
                actionRow(title: "打开 Annona", systemImage: "app.badge") {
                    if let app = NSWorkspace.shared.urlForApplication(
                        withBundleIdentifier: AppDefaults.bundleID
                    ) {
                        NSWorkspace.shared.open(app)
                    }
                } pageURL: { nil }

            case .installFailed:
                actionRow(title: "重试安装", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await updater.install() }
                } pageURL: { nil }

            case .failed:
                actionRow(title: "打开发布页", systemImage: "safari") {
                } pageURL: { AppInfo.releasesURL }

            default:
                EmptyView()
            }
        }
    }

    /// 更新相关的操作行：主按钮 + 下载页兜底。校验/安装失败时用户仍有退路。
    private func actionRow(title: String,
                           systemImage: String,
                           action: @escaping () -> Void,
                           pageURL: @escaping () -> URL?) -> some View {
        HStack(spacing: 12) {
            Button {
                action()
            } label: {
                Label(title, systemImage: systemImage)
                    .font(Tokens.Font.micro)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Tokens.bannerText)

            if let url = pageURL() {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("打开下载页", systemImage: "arrow.up.right")
                        .font(Tokens.Font.micro)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Tokens.textSecondary)
            }
        }
        .padding(.top, 4)
    }

    private var statusColor: Color {
        switch updater.status {
        case .available:             return Tokens.up
        case .downloading, .installing: return Tokens.bannerText
        case .installed:             return Tokens.down
        case .needsRestart:          return Tokens.bannerText
        case .installFailed:         return Tokens.up.opacity(0.8)
        case .upToDate:              return Tokens.down
        case .failed:                return Tokens.up.opacity(0.8)
        case .notPublished:          return Tokens.textTertiary
        case .checking:              return Tokens.textSecondary
        case .idle:                  return Tokens.textTertiary
        }
    }

    // MARK: 链接与退出

    private var linkSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            linkRow("GitHub 仓库", AppInfo.repoURL)
            linkRow("问题反馈", AppInfo.issuesURL)
            linkRow("数据来源 · \(AppInfo.dataSourceName)", AppInfo.dataSourceURL)
        }
    }

    private func linkRow(_ title: String, _ url: URL?) -> some View {
        Button {
            if let url { NSWorkspace.shared.open(url) }
        } label: {
            HStack {
                Text(title)
                    .font(Tokens.Font.caption)
                    .foregroundStyle(Tokens.textSecondary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
    }

    private var quitRow: some View {
        HStack(spacing: 6) {
            Text(AppInfo.license)
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
            Spacer()
            Button("退出 Annona") {
                NSApp.terminate(nil)
            }
            .controlSize(.small)
        }
    }

    // MARK: 工具

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Tokens.Font.micro)
            .foregroundStyle(Tokens.textTertiary)
            .padding(.bottom, 4)
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }
}
