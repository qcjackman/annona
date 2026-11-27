import SwiftUI

/// 省份选择浮层：大区横排 + 省份网格。
///
/// 原来是一个 31 项的分组菜单，展开后要滚很久——「太吓人了」。
/// 改成两级：上面 7 个大区横向一排（高度固定 24pt），下面只显示当前大区的 3–7 个省，
/// 四列排布最多两行。整个浮层 288×120 左右，一次看完。
struct ProvincePicker: View {
    let current: String
    var onSelect: (String) -> Void

    /// 默认展开当前省份所在的大区，省一次点击
    @State private var activeRegion: String

    init(current: String, onSelect: @escaping (String) -> Void) {
        self.current = current
        self.onSelect = onSelect
        _activeRegion = State(initialValue: Province.regionName(of: current) ?? Province.regions[0].name)
    }

    private var provinces: [String] {
        Province.regions.first { $0.name == activeRegion }?.provinces ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            regionBar
            provinceGrid
        }
        .padding(10)
        .frame(width: 306)
    }

    private var regionBar: some View {
        HStack(spacing: 4) {
            ForEach(Province.regions) { region in
                let active = region.name == activeRegion
                Button {
                    activeRegion = region.name
                } label: {
                    Text(region.name)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Tokens.bannerText : Tokens.textSecondary)
                        // 不加 fixedSize 的话，「华北」会被压成上下两行，
                        // 第一个 chip 变高，整排就不齐了
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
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
        }
    }

    private var provinceGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                  spacing: 6) {
            ForEach(provinces, id: \.self) { p in
                let isCurrent = p == current
                Button {
                    onSelect(p)
                } label: {
                    Text(p)
                        .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                        .lineLimit(1)
                        .foregroundStyle(isCurrent ? Tokens.textPrimary : Tokens.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isCurrent ? Tokens.rowHover : Tokens.control.opacity(0.45))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
