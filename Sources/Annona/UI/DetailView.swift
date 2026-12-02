import SwiftUI
import Charts
import AppKit

// MARK: - 面板根视图（总览 / 详情切换）

struct PanelRoot: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if state.showingSettings {
                SettingsView()
            } else if state.showingNationRank {
                NationRankView()
            } else if state.showingLottery {
                LotteryView()
            } else if let id = state.selectedMetric {
                DetailView(metricID: id) { state.selectedMetric = nil }
            } else {
                OverviewPanel()
            }
        }
    }
}

// MARK: - 指标详情

struct DetailView: View {
    let metricID: MetricID
    var onBack: () -> Void

    @EnvironmentObject private var state: AppState

    private var spec: MetricSpec { MetricCatalog.spec(metricID) }
    private var quote: Quote { state.quote(metricID) }

    var body: some View {
        // 结构说明：不用 ScrollView。
        //
        // 详情页"一屏看完"是硬需求，而 ScrollView 只要容器矮一点就会滚——
        // 具体矮多少取决于 MenuBarExtra 窗口的实测高度，不可控。
        // 改成固定高度 + 弹性图表：窗口高则图表舒展，窗口矮则图表自己缩，
        // **永远不会产生滚动**。
        VStack(alignment: .leading, spacing: 0) {
            navBar
            VStack(alignment: .leading, spacing: 0) {
                valueBlock
                if metricID == .fuelEvent {
                    fuelHistoryBlock
                    Spacer(minLength: 0)
                } else {
                    chartBlock
                    costBlock
                    eventBlock
                }
                sourceBlock
            }
            .padding(.horizontal, Tokens.Size.panelPadding)
            .padding(.bottom, 12)
        }
        .frame(width: Tokens.Size.panelWidth)
        .frame(maxHeight: detailHeight, alignment: .top)
        .background(Tokens.window)
    }

    /// 660 是常规屏的目标值；小屏笔记本（如 1280×800）要跟着缩，否则底部会被切
    private var detailHeight: CGFloat {
        let visible = NSScreen.main?.visibleFrame.height ?? 800
        return min(Tokens.Size.detailMaxHeight, visible - 120)
    }

    private var navBar: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text(spec.displayName)
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Spacer()

            if spec.scopeKind != .national {
                Text(state.province)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Tokens.control, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    private var valueBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                // 与后面的 unit 同字号，前后对称，不抢大数字
                if let symbol = spec.currency?.symbol, quote.value != nil {
                    Text(symbol)
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                Text(QuoteFormatter.value(quote.value, decimals: spec.decimals))
                    .font(Tokens.Font.display)
                    .foregroundStyle(Tokens.textPrimary)
                if !spec.unit.isEmpty {
                    Text(spec.unit)
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            HStack(spacing: 8) {
                if metricID != .fuelEvent {
                    Text(QuoteFormatter.delta(quote, spec: spec))
                        .font(Tokens.Font.caption)
                        .foregroundStyle(deltaColor)
                }
                if quote.state == .nochange {
                    Text("本轮未调整")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                if quote.state == .stale {
                    Text("· \(QuoteFormatter.dataTimeLabel(quote))")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            .padding(.top, 3)
        }
        .padding(.top, 2)
    }

    private var deltaColor: Color {
        guard let change = quote.change else { return Tokens.textTertiary }
        if quote.state == .nochange || abs(change) < 0.000_001 { return Tokens.flat }
        return Tokens.deltaColor(for: change)
    }

    private var chartBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if quote.series.count > 1 {
                Chart(Array(quote.series.enumerated()), id: \.offset) { item in
                    // 基线必须显式给 domain 下限。
                    // 只写 `y:` 时基线是 0，而 0 远低于 y 轴下限（如 7.89），
                    // Swift Charts 会按比例把 0 外推到 frame 之外，
                    // 结果是一片绿色盖住下面的文字（实测溢出约 175pt）。
                    AreaMark(
                        x: .value("序", item.offset),
                        yStart: .value("底", chartDomain.lowerBound),
                        yEnd: .value("值", item.element)
                    )
                    .foregroundStyle(
                        LinearGradient(colors: [chartColor.opacity(0.18), chartColor.opacity(0.02)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .interpolationMethod(.catmullRom)
                    LineMark(
                        x: .value("序", item.offset),
                        y: .value("值", item.element)
                    )
                    .foregroundStyle(chartColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: chartDomain)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                // 弹性高度：吃掉 VStack 的剩余空间。
                // minHeight 保证窗口极矮时曲线仍可辨认，maxHeight 防止它无限膨胀。
                .frame(minHeight: 72, maxHeight: .infinity)
                .layoutPriority(-1)
                .clipped()

                HStack(spacing: 6) {
                    Text(quote.seriesLabel ?? "历史序列")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                    Spacer(minLength: 4)
                    if chartDomain.lowerBound > 0 {
                        // 用统一的格式化函数，别在这里手搓 String(format:)——
                        // 格式串里嵌插值容易在层层转义中失效（曾输出 7.889500）
                        Text(QuoteFormatter.value(chartDomain.lowerBound, decimals: spec.decimals)
                             + " – "
                             + QuoteFormatter.value(chartDomain.upperBound, decimals: spec.decimals))
                            .font(Tokens.Font.microMono)
                            .foregroundStyle(Tokens.textTertiary)
                    }
                }
            } else {
                emptyChart
            }
        }
        .padding(.top, 16)
    }

    /// y 轴范围：不用 0 起点，否则金价这种高位小波动的曲线会被压成一条直线
    private var chartDomain: ClosedRange<Double> {
        guard let low = quote.series.min(), let high = quote.series.max() else { return 0...1 }
        let pad = max((high - low) * 0.15, max(abs(high) * 0.0005, 0.01))
        return (low - pad)...(high + pad)
    }

    /// 没有历史序列时不留白框：说清为什么没有，比一个空图表诚实
    private var emptyChart: some View {
        VStack(spacing: 5) {
            Image(systemName: "chart.line.flattrend.xyaxis")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(Tokens.textTertiary.opacity(0.55))
            Text("暂无历史数据")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
            Text(noHistoryReason)
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Tokens.Size.chartHeight * 0.62)
    }

    private var noHistoryReason: String {
        "该省暂无可解析的调价历史\n可打开来源页面核对"
    }

    private var chartColor: Color {
        guard let first = quote.series.first, let last = quote.series.last else { return Tokens.flat }
        return Tokens.deltaColor(for: last - first)
    }

    /// 调价历史：近几次调价的日期与结果。
    ///
    /// 这个指标原本只有一个「14 天」，配一张空图表——信息量还不如列表。
    /// 真正有用的是「今年降了几次、每次降多少」，所以详情页改成时间线。
    @ViewBuilder
    private var fuelHistoryBlock: some View {
        let items = Array(state.fuelHistory.prefix(10))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Divider().overlay(Tokens.hairline).padding(.vertical, 10)

                HStack {
                    Text("历次调价")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                    Spacer()
                    Text("近 \(items.count) 次")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                .padding(.bottom, 4)

                ForEach(items) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(FuelCalendar.mmdd(entry.date))
                            .font(Tokens.Font.microMono)
                            .foregroundStyle(Tokens.textTertiary)
                            .frame(width: 42, alignment: .leading)
                        Text(FuelCalendar.shortResult(entry.result))
                            .font(Tokens.Font.caption)
                            .foregroundStyle(historyColor(entry.result))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(entry.weekday)
                            .font(Tokens.Font.micro)
                            .foregroundStyle(Tokens.textDisabled)
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private func historyColor(_ result: String) -> Color {
        if result.contains("上涨") { return Tokens.up }
        if result.contains("下跌") { return Tokens.down }
        return Tokens.textSecondary
    }

    /// 按当前价格测算加油成本。
    ///
    /// 参数（油箱容量、百公里油耗）来自设置，默认 50 L / 7.5 L，不联网。
    /// 这是「只做油价」之后才值得做的事——金价加不了"加满一箱多少钱"。
    @ViewBuilder
    private var costBlock: some View {
        // 双重防御：即使磁盘里有历史遗留的非法参数（0 / 负数），也不渲染测算，
        // 避免显示 ¥0.00 或负价格。正常路径下设置页已 clamp。
        if metricID.isGrade, let price = quote.value,
           state.tankCapacity > 0, state.fuelConsumption > 0 {
            let tank = state.tankCapacity
            let consumption = state.fuelConsumption

            VStack(alignment: .leading, spacing: 0) {
                Divider().overlay(Tokens.hairline).padding(.vertical, 10)

                Text("按当前价格测算")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)

                costRow("加满一箱（\(trim(tank)) L）", money(price * tank))

                costRow("每公里油费",
                        money(price * consumption / 100) + "  ·  \(trim(consumption)) L/100km")

                if let change = quote.change, abs(change) >= 0.000_001 {
                    let diff = abs(change) * tank
                    let isCheaper = change < 0
                    costRow("本次调价（\(trim(tank)) L）",
                            (isCheaper ? "省 " : "多花 ") + money(diff),
                            isCheaper ? Tokens.down : Tokens.up)
                }
            }
        }
    }

    private func costRow(_ label: String, _ value: String, _ color: Color = Tokens.textPrimary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(value)
                .font(Tokens.Font.value)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.top, 7)
    }

    private func money(_ v: Double) -> String {
        "¥" + String(format: "%.2f", v)
    }

    /// 50.0 → 50；7.5 → 7.5
    private func trim(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    private var eventBlock: some View {
        let eventQuote = state.quote(.fuelEvent)
        return VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(Tokens.hairline).padding(.vertical, 10)
            Text("下一次调价窗口")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(eventQuote.value.map { "\(Int($0)) 天" } ?? "待定")
                    .font(Tokens.Font.body)
                    .foregroundStyle(Tokens.textPrimary)
                if eventQuote.value != nil {
                    Text("后")
                        .font(Tokens.Font.caption)
                        .foregroundStyle(Tokens.textSecondary)
                }
            }
            .padding(.top, 3)
            if let note = eventQuote.note {
                Text(note)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.top, 6)
            }
            Text("以发改委公告为准")
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.textTertiary)
                .padding(.top, 4)
        }
    }

    /// 日粒度数据给出「数据 11-27」，时粒度只给抓取时刻，避免「刚刚 · 抓取 13:12」这种重复
    private var sourceLine: String {
        // 备源数据不能冒用主源署名——用户有权知道看到的是哪家的数
        let name = quote.sourceOverride ?? spec.sourceName
        if QuoteFormatter.isDateGranular(quote) {
            return "来源 \(name) · \(QuoteFormatter.dataTimeLabel(quote)) · 抓取 \(QuoteFormatter.clock(quote.fetchedAt))"
        }
        return "来源 \(name) · 抓取 \(QuoteFormatter.clock(quote.fetchedAt))"
    }

    private var sourceBlock: some View {
        Button {
            if let raw = spec.sourceURL, let url = URL(string: raw) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 4) {
                Text(sourceLine)
                if spec.sourceURL != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .font(Tokens.Font.micro)
            .foregroundStyle(spec.sourceURL == nil ? Tokens.textTertiary : Tokens.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(spec.sourceURL == nil)
        .help(spec.sourceURL == nil ? "该指标无公开来源页" : "在浏览器中打开数据来源")
        .padding(.top, 10)
    }
}
