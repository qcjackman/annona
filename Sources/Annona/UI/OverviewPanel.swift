import SwiftUI
import AppKit

// MARK: - 指标行

struct MetricRow: View {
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
                    // 币种符号：小一号 + 三级色，能认出来但不抢数字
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
        case .nochange:            return Tokens.textTertiary
        case .closed:              return Tokens.textTertiary
        default:                   return spec.isDerived ? Tokens.textTertiary : Tokens.warn
        }
    }

    private var nameColor: Color {
        switch quote.state {
        case .unavailable, .stale: return Tokens.textSecondary
        case .closed:              return Tokens.textSecondary
        default:                   return spec.isDerived ? Tokens.textSecondary : Tokens.textPrimary
        }
    }

    private var valueColor: Color {
        switch quote.state {
        case .unavailable, .stale, .closed: return Tokens.textSecondary
        default:                            return Tokens.textPrimary
        }
    }

    /// 无数据时不给符号——「¥—」比「—」更像坏了
    private var valueSymbol: String? {
        guard quote.value != nil, quote.state != .unavailable else { return nil }
        return spec.currency?.symbol
    }

    private var valueText: String {
        guard let value = quote.value, quote.state != .unavailable else { return "—" }
        if spec.id == .fuelEvent {
            return "\(Int(value)) 天"
        }
        let number = QuoteFormatter.value(value, decimals: spec.decimals)
        return spec.id == .lpr5y ? number + "%" : number
    }

    private var deltaText: String {
        QuoteFormatter.delta(quote, spec: spec)
    }

    private var deltaColor: Color {
        guard let change = quote.change else { return Tokens.textTertiary }
        if quote.state == .nochange || abs(change) < 0.000_001 {
            return Tokens.flat
        }
        return Tokens.deltaColor(for: change)
    }
}

// MARK: - 分组卡

struct GroupCard: View {
    let group: MetricGroup
    let items: [MetricID]
    let meta: String
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text("\(group.displayName) · \(displayMeta)")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .lineLimit(1)
                if !allMock, let url = groupSourceURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Tokens.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("在浏览器中打开数据来源")
                }
                Spacer(minLength: 4)
                Text(trailingMeta)
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .lineLimit(1)
            }
            .frame(height: Tokens.Size.groupHeaderHeight)

            ForEach(items) { id in
                MetricRow(spec: MetricCatalog.spec(id), quote: state.quote(id)) {
                    state.selectedMetric = id
                }
            }

            if group == .energy {
                fuelBanner
            }
        }
        .padding(.horizontal, Tokens.Size.cardPaddingH)
        .padding(.vertical, Tokens.Size.cardPaddingV)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Tokens.card)
        )
    }

    private var allMock: Bool {
        items.allSatisfy {
            let q = state.quote($0)
            return q.isMock && q.state != .unavailable
        }
    }

    /// 组头第二段：整组演示时写「演示数据」，否则写数据来源（用户要求标注来源）
    private var displayMeta: String {
        allMock ? "演示数据" : sourceLabel
    }

    private var sourceLabel: String {
        guard let first = items.first else { return meta }
        let name = MetricCatalog.spec(first).sourceName
        let short = name.components(separatedBy: " · ").first ?? name
        switch short {
        case "上海黄金交易所":       return "上金所"
        case "全国银行间同业拆借中心": return "拆借中心"
        default:                    return short
        }
    }

    private var groupSourceURL: URL? {
        guard let first = items.first,
              let raw = MetricCatalog.spec(first).sourceURL else { return nil }
        return URL(string: raw)
    }

    private var trailingMeta: String {
        switch group {
        case .energy:
            if let d = state.quote(.fuelEvent).value {
                return "距调价 \(Int(d)) 天"
            }
            return "调价日历"
        case .metal:   return "盘中"
        case .finance: return "即期"
        }
    }

    private var fuelBanner: some View {
        let q = state.quote(.fuelEvent)
        return HStack(spacing: 0) {
            // 天数已在组头右侧显示，这里不重复；只讲「下次哪天、上次变了多少」
            Text(q.note ?? (q.value == nil ? "调价日期待定" : "距调价 \(Int(q.value!)) 天"))
                .font(Tokens.Font.micro)
                .foregroundStyle(Tokens.bannerText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: Tokens.Size.bannerHeight)
    }
}

// MARK: - 面板

struct OverviewPanel: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        .frame(width: Tokens.Size.panelWidth)
        .frame(height: panelHeight, alignment: .top)
        .background(Tokens.window)
        .task {
            state.startRotation()
            await state.refresh(force: true)   // 打开即强刷
        }
        .onDisappear { state.stopRotation() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            // 31 个省按大区分组。只列 7 个的话，山东、河南这些地方的用户根本选不到自己。
            Menu(state.province) {
                ForEach(Province.regions) { region in
                    Section(region.name) {
                        ForEach(region.provinces, id: \.self) { p in
                            Button {
                                guard p != state.province else { return }
                                state.province = p
                                Task { await state.refresh(force: true) }
                            } label: {
                                if p == state.province {
                                    Label(p, systemImage: "checkmark")
                                } else {
                                    Text(p)
                                }
                            }
                        }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize()
            .font(Tokens.Font.micro)

            Spacer()

            Text(lastRefreshText)
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textTertiary)

            Button {
                Task { await state.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
                    .rotationEffect(.degrees(state.isRefreshing ? 360 : 0))
                    .animation(state.isRefreshing
                               ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                               : .default, value: state.isRefreshing)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    private var lastRefreshText: String {
        guard let last = state.lastRefresh else { return "—" }
        return QuoteFormatter.clock(last) + " 更新"
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if state.visibleMetricIDs.isEmpty {
            emptyState
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: Tokens.Size.groupGap) {
                    ForEach(state.groups, id: \.0) { group, items in
                        GroupCard(group: group, items: items, meta: groupMeta(group))
                    }
                }
                .padding(.horizontal, Tokens.Size.panelPadding)
                .padding(.bottom, 8)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "square.dashed")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Tokens.textTertiary)
                .padding(.bottom, 16)
            Text("还没有添加指标")
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)
            Text("选几个你关心的数据，\n我每天帮你看一眼。")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textTertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Button("恢复默认") {
                state.visibleMetricIDs = MetricCatalog.defaultVisible
            }
            .buttonStyle(.plain)
            .font(Tokens.Font.caption)
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .background(Tokens.textPrimary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .foregroundStyle(Color(hex: 0x0B0B0C))
            .padding(.top, 16)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Text(state.lastFailure ?? "数据仅供参考 · 以官方发布为准")
                .font(Tokens.Font.micro)
                .foregroundStyle(state.lastFailure == nil ? Tokens.textTertiary : Tokens.warn)
                .lineLimit(1)
            Spacer(minLength: 4)
            if state.hasMockData {
                Text("含演示数据")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.warn)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Tokens.bannerBG, in: Capsule())
                    .overlay(Capsule().stroke(Tokens.bannerBorder, lineWidth: 0.5))
            }
            Text("\(state.visibleMetricIDs.count) 项")
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textTertiary)
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.footerHeight)
    }

    // MARK: 高度（容量计算见 边界与兜底规范 §4.1）

    private var panelHeight: CGFloat {
        let headerH = Tokens.Size.headerHeight
        let footerH = Tokens.Size.footerHeight
        guard !state.visibleMetricIDs.isEmpty else {
            return Tokens.Size.panelMinHeight
        }
        var contentH: CGFloat = 0
        let groups = state.groups
        for (index, entry) in groups.enumerated() {
            let rows = CGFloat(entry.1.count)
            contentH += Tokens.Size.cardPaddingV * 2
            contentH += Tokens.Size.groupHeaderHeight
            contentH += rows * Tokens.Size.rowHeight
            if entry.0 == .energy {
                contentH += Tokens.Size.bannerHeight + 6
            }
            if index < groups.count - 1 {
                contentH += Tokens.Size.groupGap
            }
        }
        contentH += 8 // 底部留白
        return min(headerH + contentH + footerH, Tokens.Size.panelMaxHeight)
    }

    private func groupMeta(_ group: MetricGroup) -> String {
        switch group {
        case .energy:
            let f = DateFormatter()
            f.dateFormat = "MM-dd"
            let d = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
            return "\(f.string(from: d)) 24:00 起执行"
        case .metal:
            return "盘中实时"
        case .finance:
            return "即期 / 每月 20 日"
        }
    }
}
