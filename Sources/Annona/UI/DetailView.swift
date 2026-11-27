import SwiftUI
import Charts
import AppKit

// MARK: - 面板根视图（总览 / 详情切换）

struct PanelRoot: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            if let id = state.selectedMetric {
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
        VStack(alignment: .leading, spacing: 0) {
            navBar
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    valueBlock
                    chartBlock
                    if metricID == .fuel92 || metricID == .fuel95 || metricID == .diesel0 {
                        eventBlock
                    }
                    sourceBlock
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 16)
            }
        }
        .frame(width: Tokens.Size.panelWidth)
        .frame(maxHeight: Tokens.Size.panelMaxHeight, alignment: .top)
        .background(Tokens.window)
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
                Text(QuoteFormatter.delta(quote, spec: spec))
                    .font(Tokens.Font.caption)
                    .foregroundStyle(deltaColor)
                if metricID == .london {
                    Text("日内")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                if quote.state == .nochange {
                    Text("本轮未调整")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
                if let semantic = QuoteFormatter.semanticDelta(quote, spec: spec) {
                    Text("人民币\(semantic)")
                        .font(Tokens.Font.caption)
                        .foregroundStyle(Tokens.textTertiary)
                }
                if quote.state == .stale {
                    Text("· \(QuoteFormatter.dataTimeLabel(quote))")
                        .font(Tokens.Font.micro)
                        .foregroundStyle(Tokens.textTertiary)
                }
            }
            .padding(.top, 4)
        }
        .padding(.top, 4)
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
                .frame(height: Tokens.Size.chartHeight)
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
        switch metricID {
        case .london:
            return "Gold API 只提供当前价\n曲线需本地积累一段时间后生成"
        case .cngoldEst:
            return "折算金价由上两项实时计算\n历史曲线随伦敦金积累"
        case .au9999, .autd:
            return "交易所行情源只提供当日分时\n关闭状态下无历史数据"
        default:
            return "该数据源未提供历史序列"
        }
    }

    private var chartColor: Color {
        guard let first = quote.series.first, let last = quote.series.last else { return Tokens.flat }
        return Tokens.deltaColor(for: last - first)
    }

    private var eventBlock: some View {
        let eventQuote = state.quote(.fuelEvent)
        return VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(Tokens.hairline).padding(.vertical, 16)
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
        if QuoteFormatter.isDateGranular(quote) {
            return "来源 \(spec.sourceName) · \(QuoteFormatter.dataTimeLabel(quote)) · 抓取 \(QuoteFormatter.clock(quote.fetchedAt))"
        }
        return "来源 \(spec.sourceName) · 抓取 \(QuoteFormatter.clock(quote.fetchedAt))"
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
        .padding(.top, 20)
    }
}
