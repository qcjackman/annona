import SwiftUI

/// 首页卡片：两彩种最新开奖 + 我的追号，直接排在油价与全国对比下面。
///
/// 这里只做「一眼看到」：完整管理（添加/删除/启停/历史比对）仍在彩票分页。
/// 点击任意一行都进分页，避免首页塞太多交互。
struct LotteryHomeCard: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var lottery = LotteryState.shared
    @ObservedObject private var chase = ChaseStore.shared

    /// 只显示用户开启的彩种及其追号
    private var visibleTickets: [ChaseTicket] {
        chase.tickets.filter { lottery.visibleGames.contains($0.game) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Tokens.hairline).padding(.vertical, 6)

            ForEach(lottery.enabledGames) { game in drawRow(game) }

            Divider().overlay(Tokens.hairline).padding(.vertical, 6)
            chaseSection

            Text("开奖数据来自官方 · 不提供购彩 · 理性购彩")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .padding(.top, 6)
        }
        .padding(.horizontal, Tokens.Size.cardPaddingH)
        .padding(.vertical, Tokens.Size.cardPaddingV)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Tokens.card))
        .task { await lottery.refreshIfNeeded() }
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 6) {
            PanelSectionCaption(text: "彩票 · 追号")
            Spacer(minLength: 4)
            if lottery.lastError != nil {
                Text("暂时没取到")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.warn)
            }
            Button {
                state.showingLottery = true
            } label: {
                HStack(spacing: 2) {
                    Text("全部")
                        .font(Tokens.Font.micro)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 最新开奖

    private func drawRow(_ game: LotteryGame) -> some View {
        HStack(spacing: 6) {
            Text(game == .ssq ? "双色" : "大乐")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textSecondary)
                .frame(width: 26, alignment: .leading)

            if let draw = lottery.draws[game]?.first {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text("第 \(LotteryFormat.issue(draw.issue)) 期")
                            .font(Tokens.Font.microMono)
                            .foregroundStyle(Tokens.textPrimary)
                        Text(LotteryFormat.date(draw.date))
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                    Text(draw.numbersText)
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 2)
                if let first = draw.prizeAmounts["一等奖"] {
                    Text(LotteryFormat.money(first))
                        .font(Tokens.Font.microMono)
                        .foregroundStyle(Tokens.bannerText)
                        .lineLimit(1)
                }
            } else {
                Text("开奖结果还没更新")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                Spacer(minLength: 2)
            }
        }
        .frame(height: 36)
        .contentShape(Rectangle())
        .onTapGesture { state.showingLottery = true }
    }

    // MARK: 我的追号

    private var chaseSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("我的追号")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                Spacer(minLength: 4)
                Text("\(visibleTickets.count) 注")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
            .padding(.bottom, 4)

            let tickets = Array(visibleTickets.prefix(5))
            if tickets.isEmpty {
                HStack(spacing: 6) {
                    Text("还没有追号")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                    Spacer(minLength: 4)
                    Button("去添加") { state.showingLottery = true }
                        .font(Tokens.Font.micro)
                        .buttonStyle(.plain)
                        .foregroundStyle(Tokens.bannerText)
                }
                .frame(height: 26)
            } else {
                ForEach(tickets) { ticket in ticketRow(ticket) }
                if visibleTickets.count > tickets.count {
                    Text("还有 \(visibleTickets.count - tickets.count) 注，点「全部」看")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.top, 2)
                }
            }
        }
    }

    private func ticketRow(_ ticket: ChaseTicket) -> some View {
        let latestDraw = lottery.draws[ticket.game]?.first
        let result = latestDraw.flatMap { chase.result(for: ticket, issue: $0.issue) }

        return HStack(spacing: 5) {
            Circle()
                .fill(ticket.enabled ? Tokens.down : Tokens.textDisabled)
                .frame(width: 4, height: 4)

            Text(ticket.game == .ssq ? "双" : "乐")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .frame(width: 11, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    LotteryBalls(ticket: ticket, draw: latestDraw,
                                 highlighted: result?.hit.isWin == true)
                        .opacity(ticket.enabled ? 1 : 0.45)

                    Spacer(minLength: 2)

                    if let result {
                        Text(result.hit.level)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(result.hit.isWin ? Tokens.bannerText : Tokens.textTertiary)
                            .lineLimit(1)
                        if result.hit.isWin, let amount = result.hit.amount {
                            Text(LotteryFormat.money(amount))
                                .font(Tokens.Font.microMono)
                                .foregroundStyle(Tokens.up)
                                .lineLimit(1)
                        }
                    } else {
                        Text(ticket.enabled ? "等开奖" : "已停用")
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                }

                if let latestDraw {
                    Text("第 \(LotteryFormat.issue(latestDraw.issue)) 期 · \(LotteryFormat.date(latestDraw.date))")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
        }
        .frame(minHeight: 38)
        .contentShape(Rectangle())
        .onTapGesture { state.showingLottery = true }
    }
}
