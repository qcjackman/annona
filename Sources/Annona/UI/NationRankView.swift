import SwiftUI

/// 全国油价排行榜。
///
/// 31 个省排成**两列**而不是一列长表：一列需要 800pt 以上，非滚不可，
/// 而「看一眼排名」这件事不该需要滚动。两列 16 行，一屏看完。
///
/// 左右两列是**连续排名**（左 1→16，右 17→31），不是左右交叉，
/// 因为排名列表的直觉是从上往下数。
struct NationRankView: View {
    @EnvironmentObject private var state: AppState

    private var rank: NationRank? { state.nationRank }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            navBar
            gradeTabs
            list
            footer
        }
        .frame(width: Tokens.Size.panelWidth)
        .background(Tokens.window)
    }

    // MARK: 导航

    private var navBar: some View {
        HStack(spacing: 6) {
            Button {
                state.showingNationRank = false
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .buttonStyle(.plain)
            .frame(width: 20, height: 20)

            Text("全国油价排行")
                .font(Tokens.Font.bodyMedium)
                .foregroundStyle(Tokens.textPrimary)

            Spacer()

            if let rank {
                Text("\(rank.total) 省")
                    .font(Tokens.Font.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .frame(height: Tokens.Size.headerHeight)
    }

    // MARK: 标号切换

    private var gradeTabs: some View {
        HStack(spacing: 4) {
            ForEach(MetricID.grades) { id in
                let active = state.nationMetric == id
                Button {
                    state.nationMetric = id
                } label: {
                    Text(label(id))
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Tokens.bannerText : Tokens.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? Tokens.bannerBG : Tokens.control)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(active ? Tokens.bannerBorder : .clear, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.Size.panelPadding)
        .padding(.bottom, 8)
    }

    private func label(_ id: MetricID) -> String {
        switch id {
        case .fuel92:  return "92#"
        case .fuel95:  return "95#"
        case .fuel98:  return "98#"
        default:       return "0# 柴油"
        }
    }

    // MARK: 榜单

    @ViewBuilder
    private var list: some View {
        if let rank {
            let items = rank.sorted
            let half = (items.count + 1) / 2

            HStack(alignment: .top, spacing: 14) {
                column(Array(items.prefix(half)), start: 1, rank: rank)
                column(Array(items.dropFirst(half)), start: half + 1, rank: rank)
            }
            .padding(.horizontal, Tokens.Size.panelPadding)
        } else {
            Text("全国数据尚未就绪")
                .font(Tokens.Font.caption)
                .foregroundStyle(Tokens.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        }
    }

    private func column(_ items: [NationRank.Entry], start: Int, rank: NationRank) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { offset, entry in
                row(position: start + offset, entry: entry, rank: rank)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(position: Int, entry: NationRank.Entry, rank: NationRank) -> some View {
        let isSelf = entry.name == rank.selfEntry?.name
        return HStack(spacing: 0) {
            Text("\(position)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Tokens.textTertiary)
                .frame(width: 17, alignment: .trailing)
            Text(entry.name)
                .font(.system(size: 11, weight: isSelf ? .semibold : .regular))
                .foregroundStyle(isSelf ? Tokens.textPrimary : Tokens.textSecondary)
                .lineLimit(1)
                .padding(.leading, 5)
            Spacer(minLength: 2)
            Text(QuoteFormatter.value(entry.price, decimals: 2))
                .font(.system(size: 11, weight: isSelf ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(priceColor(position: position, total: rank.total, isSelf: isSelf))
        }
        .frame(height: 24)
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isSelf ? Tokens.rowHover : .clear)
        )
    }

    private func priceColor(position: Int, total: Int, isSelf: Bool) -> Color {
        if position == 1 { return Tokens.up }            // 全国最贵
        if position == total { return Tokens.down }      // 全国最低
        return isSelf ? Tokens.textPrimary : Tokens.textSecondary
    }

    // MARK: 汇总

    @ViewBuilder
    private var footer: some View {
        if let rank, let me = rank.selfEntry {
            HStack(spacing: 0) {
                Text("均价 " + QuoteFormatter.value(rank.average, decimals: 2))
                Spacer(minLength: 6)
                Text("极差 " + QuoteFormatter.value(rank.spread, decimals: 2))
                Spacer(minLength: 6)
                Text(selfSummary(rank, me))
                    .foregroundStyle(positionColor(rank))
            }
            .font(Tokens.Font.micro)
            .foregroundStyle(Tokens.textTertiary)
            .padding(.horizontal, Tokens.Size.panelPadding)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
    }

    private func selfSummary(_ rank: NationRank, _ me: NationRank.Entry) -> String {
        guard let delta = rank.deltaFromAverage else { return "" }
        let sign = delta >= 0 ? "贵" : "低"
        return me.name + " " + sign + QuoteFormatter.value(abs(delta), decimals: 2)
    }

    private func positionColor(_ rank: NationRank) -> Color {
        if rank.isCheapest { return Tokens.down }
        if rank.isPriciest { return Tokens.up }
        return Tokens.textSecondary
    }
}
