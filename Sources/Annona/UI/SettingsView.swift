import SwiftUI
import AppKit

/// 设置页。和详情页一样，**在面板内切换**，不另开窗口。
///
/// 之前是独立的 480×520 `NSWindow`，比主面板（340 宽）大一圈，视觉上像两个不同的 App。
/// 改成面板内的一页后，宽度、配色、行距都和主面板一致，切换时只有内容变、外壳不变。
struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = UpdateChecker.shared
    @ObservedObject private var launch = LaunchAtLogin.shared

    @State private var showProvincePicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    provinceSection
                    separator
                    launchSection
                    separator
                    carSection
                    separator
                    updateSection
                    separator
                    linkSection
                    separator
                    quitRow
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 12)
            }
            // 省份浮层展开时还会再高约 105pt，上限给足，避免那时被迫滚动
            .frame(maxHeight: 640)
        }
        .frame(width: Tokens.Size.panelWidth)
        .background(Tokens.window)
    }

    // MARK: 导航

    private var navBar: some View {
        HStack(spacing: 6) {
            Button {
                state.showingSettings = false
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text("设置")
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Spacer()

            Text(AppInfo.versionWithBuild)
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    private var separator: some View {
        Divider()
            .overlay(Tokens.hairline)
            .padding(.vertical, 10)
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

    // MARK: 开机启动

    private var carSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("我的车")

            numberRow("油箱容量", value: $state.tankCapacity, unit: "升")
            numberRow("百公里油耗", value: $state.fuelConsumption, unit: "升 / 100km")

            // 把这些参数“用在哪”直接算给用户看。
            // 之前只在油品详情页显示，用户改了参数却不知道有没有生效。
            Text("用于「加满一箱」「每公里油费」测算，不联网。")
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
            sectionTitle("软件更新")

            HStack(spacing: 6) {
                Text("自动检查（每天一次）")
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
                .disabled(updater.status == .checking)
            }
            .frame(minHeight: 30)

            if case .available(let version, let url) = updater.status {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("下载 \(version)", systemImage: "arrow.down.circle")
                        .font(Tokens.Font.micro)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Tokens.bannerText)
                .padding(.top, 4)
            }
        }
    }

    private var statusColor: Color {
        switch updater.status {
        case .available:             return Tokens.up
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
