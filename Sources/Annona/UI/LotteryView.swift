import SwiftUI
import AppKit

/// 彩票追号分页。和设置页一样在面板内切换，不另开窗口。
///
/// 只做两件事：看官方开奖结果、看自己号码的比对结果。不提供购彩入口，
/// 也不做号码预测——界面底部常驻免责声明（不提供购彩服务、非兑奖凭证、理性购彩）。
struct LotteryView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var lottery = LotteryState.shared
    @ObservedObject private var chase = ChaseStore.shared

    @State private var game: LotteryGame = .ssq
    @State private var showAddForm = false
    @State private var showingHistory = false
    @State private var frontInput = ""
    @State private var backInput = ""
    @State private var formError: String?

    var body: some View {
        Group {
            if showingHistory {
                LotteryHistoryView(selection: $game) {
                    showingHistory = false
                }
            } else {
                mainPage
            }
        }
        .frame(width: Tokens.Size.panelWidth)
        .background(Tokens.window)
        .task { await lottery.refreshIfNeeded() }
        .onAppear { ensureGameVisible() }
        .onChange(of: lottery.visibleGames) { _, _ in ensureGameVisible() }
    }

    private var mainPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar

            if lottery.enabledGames.isEmpty {
                noGamesState
            } else {
                Picker("", selection: $game) {
                    ForEach(lottery.enabledGames) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 6)

                SafePanelContent(header: Tokens.Size.headerHeight + 36) {
                    VStack(alignment: .leading, spacing: 0) {
                        summary
                        separator
                        recentDraws
                        separator
                        myTickets
                        separator
                        addForm
                        separator
                        recentResults
                        separator
                        options
                    }
                    .padding(.horizontal, Tokens.Size.panelPadding)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var noGamesState: some View {
        VStack(spacing: 8) {
            Image(systemName: "ticket")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Tokens.textTertiary)
            Text("两个彩种都关着")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
            Text("去设置里打开一个吧")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
            Button("去设置") {
                state.showingLottery = false
                state.showingSettings = true
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    /// 当前选中的彩种被关掉时，自动切到还开着的第一个
    private func ensureGameVisible() {
        guard !lottery.enabledGames.isEmpty else { return }
        if !lottery.visibleGames.contains(game) {
            game = lottery.enabledGames[0]
        }
    }

    // MARK: 导航

    private var navBar: some View {
        HStack(spacing: 6) {
            Button {
                state.showingLottery = false
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text("彩票追号")
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Spacer()

            if let last = lottery.lastRefresh {
                Text(Self.clock(last))
                    .font(Tokens.Font.microMono)
                    .foregroundStyle(Tokens.textTertiary)
            }

            Button {
                Task { await lottery.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(lottery.isRefreshing ? Tokens.textTertiary : Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)
            .help("立即刷新开奖结果")
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    private var separator: some View {
        Divider().overlay(Tokens.hairline).padding(.vertical, 10)
    }

    // MARK: 摘要

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(game.displayName)
                    .font(Tokens.Font.bodyMedium)
                    .foregroundStyle(Tokens.textPrimary)
                Text(game.drawSchedule)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                Spacer(minLength: 4)
                if let issue = lottery.lastCompared[game] {
                    Text("已核对 \(LotteryFormat.issue(issue))")
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.down)
                }
            }
            if let latest = lottery.draws[game]?.first {
                HStack(spacing: 6) {
                    Text("第 \(LotteryFormat.issue(latest.issue)) 期")
                        .font(Tokens.Font.caption)
                        .foregroundStyle(Tokens.textSecondary)
                    Text(LotteryFormat.date(latest.date))
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.textTertiary)
                    Spacer(minLength: 4)
                    if latest.fuYunActive {
                        Text("福运奖生效")
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.bannerText)
                    }
                }
            } else {
                Text("还没有开奖数据")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
            if let error = lottery.lastError {
                Text(error)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 最近开奖

    private var recentDraws: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                sectionTitle("最近开奖")
                Spacer(minLength: 4)
                Button {
                    showingHistory = true
                } label: {
                    HStack(spacing: 2) {
                        Text("最近 100 期")
                            .font(Tokens.Font.micro)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(Tokens.textSecondary)
                }
                .buttonStyle(.plain)
                .help("查看最近 100 期开奖记录")
            }
            let list = lottery.draws[game] ?? []
            if list.isEmpty {
                Text("正在获取开奖结果…")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            } else {
                ForEach(list.prefix(5)) { draw in
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(LotteryFormat.issue(draw.issue))
                                .font(Tokens.Font.microMono)
                                .foregroundStyle(Tokens.textSecondary)
                            Text(LotteryFormat.date(draw.date))
                                .font(Tokens.Font.micro)
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        .frame(width: 54, alignment: .leading)

                        Text(draw.numbersText)
                            .font(Tokens.Font.microMono)
                            .foregroundStyle(Tokens.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Spacer(minLength: 2)

                        if let first = draw.prizeAmounts["一等奖"] {
                            Text(LotteryFormat.money(first))
                                .font(Tokens.Font.microMono)
                                .foregroundStyle(Tokens.bannerText)
                                .lineLimit(1)
                        }
                    }
                    .frame(height: 32)
                }
            }
        }
    }

    // MARK: 我的追号

    private var myTickets: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionTitle("我的追号")
                Spacer(minLength: 4)
                Text("\(chase.tickets(for: game).count) 注")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
            let list = chase.tickets(for: game)
            if list.isEmpty {
                Text("还没有追号，在下面添加")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            } else {
                ForEach(list) { ticket in
                    let latestDraw = lottery.draws[ticket.game]?.first
                    let result = latestDraw.flatMap { chase.result(for: ticket, issue: $0.issue) }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(ticket.enabled ? Tokens.down : Tokens.textDisabled)
                            .frame(width: 5, height: 5)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                LotteryBalls(ticket: ticket, draw: latestDraw,
                                             highlighted: result?.hit.isWin == true)
                                    .foregroundStyle(ticket.enabled ? Tokens.textPrimary : Tokens.textTertiary)
                                    .opacity(ticket.enabled ? 1 : 0.45)
                                if let result, result.hit.isWin {
                                    Text(result.hit.level)
                                        .font(Tokens.Font.micro)
                                        .foregroundStyle(Tokens.bannerText)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Button {
                                    chase.toggle(ticket.id)
                                    if !ticket.enabled { Task { await lottery.compareNow() } }
                                } label: {
                                    Image(systemName: ticket.enabled ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(ticket.enabled ? Tokens.down : Tokens.textTertiary)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    chase.remove(ticket.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Tokens.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            if let latestDraw {
                                Text("第 \(LotteryFormat.issue(latestDraw.issue)) 期 · \(LotteryFormat.date(latestDraw.date))")
                                    .font(Tokens.Font.micro)
                                    .foregroundStyle(Tokens.textTertiary)
                            }
                        }
                    }
                    .frame(minHeight: 38)
                }
            }
        }
    }

    // MARK: 添加追号

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) { showAddForm.toggle() }
                formError = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showAddForm ? "chevron.up" : "plus")
                        .font(.system(size: 9, weight: .semibold))
                    Text("添加追号")
                        .font(Tokens.Font.body)
                    Spacer(minLength: 4)
                    Text(game == .ssq ? "6 个红球 + 1 个蓝球" : "5 个前区 + 2 个后区")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                .foregroundStyle(Tokens.textSecondary)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showAddForm {
                HStack(spacing: 6) {
                    TextField(game == .ssq ? "01 02 03 04 05 06" : "01 02 03 04 05",
                              text: $frontInput)
                    TextField(game == .ssq ? "07" : "06 07", text: $backInput)
                }
                .font(Tokens.Font.microMono)
                .textFieldStyle(.roundedBorder)

                if let error = formError {
                    Text(error)
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.warn)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 3)
                }

                Button("保存这一注") {
                    let front = ChaseTicket.parse(frontInput)
                    let back = ChaseTicket.parse(backInput)
                    if let error = chase.add(game: game, front: front, back: back) {
                        formError = error
                    } else {
                        frontInput = ""
                        backInput = ""
                        formError = nil
                        // 开奖后新加的号也要立刻比对这一期，不能等到下一期
                        Task { await lottery.compareNow() }
                        withAnimation(.easeOut(duration: 0.14)) { showAddForm = false }
                    }
                }
                .controlSize(.small)
                .padding(.top, 6)

                Text("只支持单式；号码用空格或逗号隔开，前面的 0 可以不写。")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
        }
    }

    // MARK: 最近核对

    private var recentResults: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionTitle("最近核对")
                Spacer(minLength: 4)
                if !chase.results(for: game).isEmpty {
                    Button("清空") { chase.clearResults() }
                        .font(Tokens.Font.micro)
                        .buttonStyle(.plain)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            let list = chase.results(for: game)
            if list.isEmpty {
                Text("添加追号后，每期开奖自动帮你核对")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            } else {
                ForEach(list.prefix(8)) { result in
                    let ticket = chase.tickets.first { $0.id == result.ticketID }
                    let draw = drawForResult(result)

                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(LotteryFormat.issue(result.issue))
                                .font(Tokens.Font.microMono)
                                .foregroundStyle(Tokens.textTertiary)
                            Text((result.drawDate ?? draw?.date).map(LotteryFormat.date) ?? "—")
                                .font(Tokens.Font.micro)
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        .frame(width: 44, alignment: .leading)

                        if let ticket {
                            LotteryBalls(ticket: ticket, draw: draw,
                                         highlighted: result.hit.isWin)
                        } else {
                            Text("号码已删除")
                                .font(Tokens.Font.microMono)
                                .foregroundStyle(Tokens.textTertiary)
                        }
                        Spacer(minLength: 2)
                        Text(result.hit.level)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(result.hit.isWin ? Tokens.bannerText : Tokens.textTertiary)
                            .lineLimit(1)
                        Text(result.hit.displayAmount)
                            .font(Tokens.Font.microMono)
                            .foregroundStyle(result.hit.isWin ? Tokens.up : Tokens.textTertiary)
                            .frame(width: 62, alignment: .trailing)
                    }
                    .frame(height: 32)
                }
            }
        }
    }

    /// 比对记录可能比首页缓存的 5 期更旧；优先从最近开奖找，找不到再看 100 期缓存。
    private func drawForResult(_ result: ChaseResult) -> LotteryDraw? {
        lottery.draws[result.game]?.first { $0.issue == result.issue }
            ?? lottery.historyDraws[result.game]?.first { $0.issue == result.issue }
    }

    // MARK: 选项与免责

    private var options: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("自动核对（每 20 分钟）")
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: 6)
                Toggle("", isOn: $lottery.autoCheck)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            HStack(spacing: 6) {
                Text("中奖了提醒我")
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: 6)
                Toggle("", isOn: $lottery.notifyOnWin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            Text("这里只展示官方开奖结果和你保存的号码，不提供购彩、下单或兑奖服务；结果以官方公告为准，不构成购彩建议或兑奖凭证。理性购彩，量力而行。")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Tokens.Font.micro)
            .foregroundStyle(Tokens.textTertiary)
            .padding(.bottom, 4)
    }

    // MARK: 工具

    private static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }

}
