import SwiftUI
import AppKit

/// 最近 100 期开奖记录。入口在彩票页「最近开奖」右侧。
///
/// 长列表用 `LazyVStack` + 固定列头，保证滚动时号码列仍可对照；
/// 数据按彩种懒加载，已有缓存时先展示，再按 TTL 决定是否联网。
struct LotteryHistoryView: View {
    @ObservedObject private var lottery = LotteryState.shared
    @Binding var selection: LotteryGame
    var onBack: () -> Void

    private var draws: [LotteryDraw] { lottery.historyDraws[selection] ?? [] }
    private var isLoading: Bool { lottery.historyLoadingGames.contains(selection) }
    private var hasLoaded: Bool { lottery.historyDraws[selection] != nil }
    private var error: String? { lottery.historyErrors[selection] }
    private var hasGamePicker: Bool { lottery.enabledGames.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar

            if hasGamePicker {
                Picker("", selection: $selection) {
                    ForEach(lottery.enabledGames) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 6)
            }

            SafePanelContent(header: Tokens.Size.headerHeight + (hasGamePicker ? 36 : 0)) {
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    Divider().overlay(Tokens.hairline).padding(.vertical, 8)
                    content
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 12)
            }
        }
        .task(id: selection) {
            await lottery.loadHistory(for: selection)
        }
    }

    // MARK: 导航

    private var navBar: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text("开奖记录")
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Text("最近 100 期")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)

            Spacer()

            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 20, height: 20)
            } else {
                Button {
                    Task { await lottery.loadHistory(for: selection, force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Tokens.textSecondary)
                }
                .buttonStyle(.plain)
                .frame(width: 20, height: 20)
                .help("刷新最近 100 期")
            }
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    // MARK: 摘要

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(selection.displayName)
                    .font(Tokens.Font.bodyMedium)
                    .foregroundStyle(Tokens.textPrimary)
                if !draws.isEmpty {
                    Text("共 \(draws.count) 期")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                Spacer(minLength: 4)
                if let updated = lottery.historyUpdatedAt[selection] {
                    Text("更新于 \(Self.stamp(updated))")
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            Text("开奖结果以官方公告为准 · 仅展示历史记录，不提供购彩服务")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if draws.isEmpty {
            if isLoading || (!hasLoaded && error == nil) {
                loadingState
            } else if let error {
                errorState(error)
            } else {
                emptyState
            }
        } else {
            if let error {
                staleBanner(error)
                    .padding(.bottom, 6)
            }
            drawList
        }
    }

    private var drawList: some View {
        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            Section {
                ForEach(draws) { draw in
                    LotteryHistoryRow(draw: draw,
                                      isLatest: draw.issue == draws.first?.issue)
                }
            } header: {
                columnHeader
            }
        }
    }

    /// 滚动时固定在顶部的列头，长列表浏览时不用反复确认哪一列是什么。
    private var columnHeader: some View {
        HStack(spacing: 6) {
            Text("期号 / 日期")
                .frame(width: 64, alignment: .leading)
            Text("开奖号码")
            Spacer(minLength: 2)
            Text("一等奖")
                .frame(width: 58, alignment: .trailing)
        }
        .font(Tokens.Font.micro)
        .foregroundStyle(Tokens.textTertiary)
        .frame(height: 22)
        .background(Tokens.window)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Tokens.hairline)
                .frame(height: 1)
        }
    }

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在加载最近 100 期…")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Tokens.textTertiary)
            Text("暂无开奖记录")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
            Text("稍后再试，或检查网络")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
            Button("刷新") {
                Task { await lottery.loadHistory(for: selection, force: true) }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Tokens.warn)
            Text("开奖记录暂时打不开")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
            Text(message)
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("重试") {
                Task { await lottery.loadHistory(for: selection, force: true) }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    /// 有缓存但本次刷新失败：列表继续可读，同时明确告诉用户看到的是旧数据。
    private func staleBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("没刷新成功，先看看上次的记录")
                    .font(Tokens.Font.micro)
                Text(message)
                    .font(Tokens.Font.micro)
                    .lineLimit(2)
                    .opacity(0.8)
            }
            Spacer(minLength: 2)
            Button("重试") {
                Task { await lottery.loadHistory(for: selection, force: true) }
            }
            .font(Tokens.Font.micro)
            .buttonStyle(.plain)
        }
        .foregroundStyle(Tokens.warn)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Tokens.warn.opacity(0.10))
        )
    }

    // MARK: 工具

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }
}

/// 单期记录：期号/日期 + 开奖号码 + 一等奖金额。
/// 旧规则期次不展示金额，避免用新规则回算出的金额误导用户。
private struct LotteryHistoryRow: View {
    let draw: LotteryDraw
    let isLatest: Bool

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    Text(LotteryFormat.issue(draw.issue))
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.textSecondary)
                    if isLatest {
                        Text("最新")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Tokens.bannerText)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Tokens.bannerBG, in: Capsule())
                    }
                }
                Text(LotteryFormat.date(draw.date))
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
            .frame(width: 64, alignment: .leading)

            Text(draw.numbersText)
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 2)

            Group {
                if case .unsupportedLegacy = draw.ruleVersion {
                    Text("旧规则")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                } else if let first = draw.prizeAmounts["一等奖"] {
                    Text(LotteryFormat.money(first))
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.bannerText)
                } else {
                    Text("—")
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            .lineLimit(1)
            .frame(width: 58, alignment: .trailing)
        }
        .frame(height: 34)
        .padding(.horizontal, 2)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(hovering ? Tokens.rowHover : .clear)
        )
        .onHover { hovering = $0 }
    }
}
