import SwiftUI
import AppKit

/// 首页各段落的低调小标题：一道极细的竖线 + 三级灰字。
/// 只用来区分「油价 / 全国对比 / 彩票」三块，不抢数值与涨跌的视觉重心。
struct PanelSectionCaption: View {
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Capsule()
                .fill(Tokens.hairline)
                .frame(width: 2, height: 9)
            Text(text)
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .lineLimit(1)
        }
    }
}

// MARK: - 油品行

/// 一个油品标号：状态点 + 名称 + 价格 + 涨跌
struct GradeRow: View {
    let spec: MetricSpec
    let quote: Quote
    var onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5, height: 5)
                Text(spec.displayName)
                    .font(Tokens.Font.body)
                    .foregroundStyle(nameColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 7)
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    if let symbol = valueSymbol {
                        Text(symbol)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                    Text(valueText)
                        .font(Tokens.Font.value)
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                .frame(width: 72, alignment: .trailing)
                Text(deltaText)
                    .font(Tokens.Font.caption)
                    .foregroundStyle(deltaColor)
                    .lineLimit(1)
                    .frame(width: 68, alignment: .trailing)
            }
            .frame(height: Tokens.Size.rowHeight)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Tokens.rowHover : .clear)
                    .padding(.horizontal, -4)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    // MARK: 视觉状态（六态映射见 指标体系规格 §1）

    private var dotColor: Color {
        switch quote.state {
        case .unavailable, .stale: return Tokens.control
        case .nochange, .closed:   return Tokens.textTertiary
        default:                   return Tokens.warn
        }
    }

    private var nameColor: Color {
        switch quote.state {
        case .unavailable, .stale, .closed: return Tokens.textSecondary
        default:                            return Tokens.textPrimary
        }
    }

    private var valueColor: Color {
        switch quote.state {
        case .unavailable, .stale, .closed: return Tokens.textSecondary
        default:                            return Tokens.textPrimary
        }
    }

    private var valueSymbol: String? {
        guard quote.value != nil, quote.state != .unavailable else { return nil }
        return spec.currency?.symbol
    }

    private var valueText: String {
        guard let value = quote.value, quote.state != .unavailable else { return "—" }
        return QuoteFormatter.value(value, decimals: spec.decimals)
    }

    private var deltaText: String {
        QuoteFormatter.delta(quote, spec: spec)
    }

    private var deltaColor: Color {
        guard let change = quote.change else { return Tokens.textTertiary }
        if quote.state == .nochange || abs(change) < 0.000_001 { return Tokens.flat }
        return Tokens.deltaColor(for: change)
    }
}

// MARK: - 油价卡

/// 四个标号 + 调价窗口 + 全国横向对比。
///
/// 全国对比本质上是油价的参照系（「8.02 元/升贵不贵」要有全国分布才有意义），
/// 所以收在同一张卡里，不单独占一个段落；它仍可点进全国排行榜分页。
struct PriceCard: View {
    @EnvironmentObject private var state: AppState

    /// 按用户的可见配置过滤标号行——设置页可隐藏个别标号了。
    private var visibleGrades: [MetricID] {
        MetricID.grades.filter { state.visibleMetricIDs.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelSectionCaption(text: "油价")
                .padding(.bottom, 2)

            ForEach(visibleGrades) { id in
                GradeRow(spec: MetricCatalog.spec(id), quote: state.quote(id)) {
                    state.selectedMetric = id
                }
            }

            if state.visibleMetricIDs.contains(.fuelEvent) {
                Divider()
                    .overlay(Tokens.hairline)
                    .padding(.vertical, 6)

                eventBlock
            }

            // 全国对比是油价的参照系，和免责/数据日期一起留在油价卡内，
            // 不再作为独立段落占据面板底部。
            // 全国对比跟随当前标号的可见性：把 92# 关掉后，这块也要一起消失
            if let rank = state.nationRank,
               state.visibleMetricIDs.contains(rank.metric) {
                Divider()
                    .overlay(Tokens.hairline)
                    .padding(.vertical, 6)

                NationCard(embedded: true)
            }

            fuelFooter
        }
        .padding(.horizontal, Tokens.Size.cardPaddingH)
        .padding(.vertical, Tokens.Size.cardPaddingV)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Tokens.card)
        )
    }

    /// 油价专属的免责与数据日期，原先放在面板 footer，和彩票卡并排后容易误读为全局提示。
    private var fuelFooter: some View {
        HStack(spacing: 6) {
            Text(state.lastFailure ?? "数据仅供参考 · 以发改委公告为准")
                .font(Tokens.Font.micro)
                .foregroundStyle(state.lastFailure == nil ? Tokens.textTertiary : Tokens.warn)
                .lineLimit(1)

            Spacer(minLength: 4)

            if QuoteFormatter.isDateGranular(state.quote(.fuel92)) {
                Text("数据 " + QuoteFormatter.dayLabel(state.quote(.fuel92).timestamp))
                    .font(Tokens.Font.microMono)
                    .foregroundStyle(Tokens.textTertiary)
            }

            if state.hasMockData {
                Text("含演示数据")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.warn)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Tokens.bannerBG, in: Capsule())
                    .overlay(Capsule().stroke(Tokens.bannerBorder, lineWidth: 0.5))
            }
        }
        .padding(.top, 8)
    }

    private var eventBlock: some View {
        let q = state.quote(.fuelEvent)
        let days = q.value.map { Int($0) }

        return Button {
            state.selectedMetric = .fuelEvent
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "clock.badge.checkmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Tokens.bannerText)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(days.map { "距下次调价 \($0) 天" } ?? "调价日期待定")
                        .font(Tokens.Font.caption)
                        .foregroundStyle(Tokens.bannerText)
                    if let note = q.note {
                        Text(note)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.bannerText.opacity(0.72))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tokens.bannerText.opacity(0.5))
                    .padding(.top, 3)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Tokens.bannerBG)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Tokens.bannerBorder, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 全国对比卡

/// 本省 92# 在全国 31 省中的位置。
///
/// 「贵不贵」需要参照系才有意义。光看 8.02 元/升没有感觉，
/// 但「全国第 20 贵，比新疆贵 0.20、比海南便宜 1.11」立刻就有判断了。
struct NationCard: View {
    @EnvironmentObject private var state: AppState

    /// true = 嵌在油价卡内部，只画内容，不画自己的圆角卡片外壳
    var embedded: Bool = false

    var body: some View {
        if embedded {
            content
        } else {
            content
                .padding(.horizontal, Tokens.Size.cardPaddingH)
                .padding(.vertical, Tokens.Size.cardPaddingV)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Tokens.card)
                )
        }
    }

    @ViewBuilder
    private var content: some View {
        if let rank = state.nationRank,
           let me = rank.selfEntry,
           let low = rank.lowest,
           let high = rank.highest {
            Button {
                state.showingNationRank = true
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 4) {
                        PanelSectionCaption(text: "全国 \(gradeLabel(rank.metric)) 对比")
                        Spacer(minLength: 4)
                        Text("\(rank.total) 省")
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textTertiary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Tokens.textTertiary.opacity(0.7))
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(me.name)
                            .font(Tokens.Font.body)
                            .foregroundStyle(Tokens.textPrimary)
                        Text("¥" + QuoteFormatter.value(me.price, decimals: 2))
                            .font(Tokens.Font.value)
                            .foregroundStyle(Tokens.textPrimary)
                        Spacer(minLength: 4)
                        Text(positionText(rank))
                            .font(Tokens.Font.caption)
                            .foregroundStyle(positionColor(rank))
                    }

                    positionBar(rank)

                    HStack(spacing: 0) {
                        Text("最低 \(low.name) \(QuoteFormatter.value(low.price, decimals: 2))")
                        Spacer(minLength: 6)
                        Text("最高 \(high.name) \(QuoteFormatter.value(high.price, decimals: 2))")
                    }
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 「92# 汽油」→「92#」，标题里只要标号，不要重复「汽油」
    private func gradeLabel(_ id: MetricID) -> String {
        MetricCatalog.spec(id).displayName
            .components(separatedBy: " ").first ?? id.rawValue
    }

    private func positionText(_ rank: NationRank) -> String {
        if rank.isPriciest { return "全国最贵" }
        if rank.isCheapest { return "全国最低" }
        return "第 \(rank.rankFromHigh) 贵"
    }

    private func positionColor(_ rank: NationRank) -> Color {
        if rank.isCheapest { return Tokens.down }       // 便宜对车主是好事
        if rank.isPriciest { return Tokens.up }
        return Tokens.textSecondary
    }

    /// 一根细条标出本省在「最低 ← → 最高」之间的位置
    private func positionBar(_ rank: NationRank) -> some View {
        let span = max(rank.spread, 0.01)
        let lowPrice = rank.lowest?.price ?? 0
        let fraction = rank.selfEntry.map { ($0.price - lowPrice) / span } ?? 0.5

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Tokens.control)
                Circle()
                    .fill(positionColor(rank))
                    .frame(width: 5, height: 5)
                    .offset(x: max(0, min(geo.size.width - 5, geo.size.width * fraction - 2.5)))
            }
        }
        .frame(height: 5)
    }
}

// MARK: - 面板

struct OverviewPanel: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var lottery = LotteryState.shared
    @State private var showProvincePicker = false

    /// 打开面板时是否强制刷新一次。
    ///
    /// 真实运行必须是 true（「打开即刷新」是设计）。但离屏渲染时要关掉：
    /// `.task` 会发起 force refresh，而它中途会把 quotes 置空，
    /// 如果渲染流程还要接着画别的页面，就会读到空数据（实测表现为设置页的测算行消失）。
    var autoRefresh: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .overlay(alignment: .topLeading) {
            if showProvincePicker {
                provincePicker
            }
        }
        .frame(width: Tokens.Size.panelWidth)
        // 不写死高度：收敛后内容只有 5 行，展开省份选择时又会长高，
        // 固定值必然在某个状态下对不上。让内容自己决定，窗口跟着走。
        .fixedSize(horizontal: false, vertical: true)
        .measure("面板") { h in
            LayoutLog.write("panel 内容高 \(Int(h))（省份浮层 \(showProvincePicker ? "展开" : "收起")）")
        }
        .background(Tokens.window)
        .task {
            guard autoRefresh else { return }
            state.startRotation()
            await state.refresh(force: true)   // 打开即强刷
        }
        .onDisappear { state.stopRotation() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showProvincePicker.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Text(state.province)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Tokens.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Text(lastRefreshText)
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textTertiary)

            Button {
                Task {
                    // 顺序刷新：两个状态对象都在主 actor 上，async let 也不会真正并发；
                    // 先油价（用户最常看），再彩票，避免按钮看起来“只刷了一半”。
                    await state.refresh(force: true)
                    await lottery.refresh(force: true)
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isRefreshing ? Tokens.textTertiary : Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)
            .help("刷新油价与彩票")

            Button {
                state.showingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)
            .help("设置")
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    /// 任一数据源在刷新时都转灰，避免用户以为按钮没响应
    private var isRefreshing: Bool {
        state.isRefreshing || lottery.isRefreshing
    }

    /// 油价或彩票任一成功的最近时间，作为「上次更新」显示
    private var lastRefreshText: String {
        let dates = [state.lastRefresh, lottery.lastRefresh].compactMap { $0 }
        guard let last = dates.max() else { return "—" }
        return QuoteFormatter.clock(last) + " 更新"
    }

    /// 省份浮层：**浮在内容之上，不占面板高度**。
    ///
    /// 遮罩从 header 下方开始，空出省份按钮本身——否则遮罩会盖住按钮，
    /// 用户再点一次想收起时点不到。
    private var provincePicker: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.32)
                .padding(.top, Tokens.Size.headerHeight)
                .contentShape(Rectangle())
                .onTapGesture { closePicker() }

            ProvincePicker(current: state.province) { picked in
                closePicker()
                guard picked != state.province else { return }
                state.province = picked
                Task { await state.refresh(force: true) }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Tokens.rowHover)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Tokens.strongBorder, lineWidth: 0.5)
            )
            .padding(.horizontal, Tokens.Size.panelPadding)
            .padding(.top, Tokens.Size.headerHeight - 6)
        }
    }

    private func closePicker() {
        withAnimation(.easeOut(duration: 0.14)) { showProvincePicker = false }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if state.visibleMetricIDs.isEmpty {
            emptyState
        } else {
            SafePanelContent(header: Tokens.Size.headerHeight) {
                VStack(spacing: Tokens.Size.groupGap) {
                    PriceCard()
                    if lottery.hasVisibleGames {
                        LotteryHomeCard()
                    }
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 10)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "fuelpump.slash")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Tokens.textTertiary)
            Text("还没有选择要显示的指标")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
            Text("到设置里打开，或一键恢复默认")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
            Button("恢复默认") {
                state.visibleMetricIDs = MetricCatalog.defaultVisible
                state.pinnedIDs = [.fuel92]
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}
