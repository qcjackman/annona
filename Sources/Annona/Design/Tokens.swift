import SwiftUI

/// 设计令牌。唯一来源是 design/tokens.json —— 改这里必须同步改 JSON 与 styleguide.html。
enum Tokens {

    // MARK: 表面
    static let window       = Color(hex: 0x1C1C1E)
    static let card         = Color(hex: 0x232326)
    static let rowHover     = Color(hex: 0x2C2C2F)
    static let control      = Color(hex: 0x2E2E31)
    static let controlHover = Color(hex: 0x3A3A3E)

    // MARK: 文本
    static let textPrimary   = Color(hex: 0xF2F0EA)
    static let textSecondary = Color(hex: 0xA8A6A0)
    static let textTertiary  = Color(hex: 0x6E6C66)
    static let textDisabled  = Color(hex: 0x4E4C48)

    // MARK: 语义
    static let up    = Color(hex: 0xE5544F)
    static let down  = Color(hex: 0x4FA65B)
    static let flat  = Color(hex: 0x85837D)
    static let warn  = Color(hex: 0xE0952E)

    // MARK: 横幅
    static let bannerBG     = Color(hex: 0x3A2A12)
    static let bannerBorder = Color(hex: 0xE0952E).opacity(0.35)
    static let bannerText   = Color(hex: 0xF0C071)

    // MARK: 边框
    static let hairline = Color.white.opacity(0.08)
    static let strongBorder = Color.white.opacity(0.14)

    // MARK: 尺寸
    enum Size {
        static let panelWidth: CGFloat = 340
        static let panelMinHeight: CGFloat = 320
        static let panelMaxHeight: CGFloat = 560
        /// 详情页单独的高度上限。
        ///
        /// 面板只有 5 行短内容，560 绰绰有余；详情页有图表 + 成本测算 + 调价窗口 + 来源四段，
        /// 用同一个上限就必然要滚动。详情页一屏看全是硬需求，滚动条在这里是缺陷不是功能。
        static let detailMaxHeight: CGFloat = 660
        static let panelPadding: CGFloat = 12
        static let headerHeight: CGFloat = 44
        static let footerHeight: CGFloat = 32

        static let groupHeaderHeight: CGFloat = 22
        static let rowHeight: CGFloat = 26
        static let cardPaddingH: CGFloat = 12
        static let cardPaddingV: CGFloat = 8
        static let groupGap: CGFloat = 10
        static let bannerHeight: CGFloat = 28

        static let detailWidth: CGFloat = 420
        /// 详情页曲线高度。原来 180，压缩到 128 后整页才能一屏放下；
        /// 128 对 7 个点的折线仍然足够看清起伏。
        static let chartHeight: CGFloat = 128
    }

    // MARK: 字体（数字一律等宽，见 UI 设计规范 §3）
    enum Font {
        static let display      = SwiftUI.Font.system(size: 34, weight: .medium).monospacedDigit()
        static let metricLarge  = SwiftUI.Font.system(size: 26, weight: .medium).monospacedDigit()
        static let value        = SwiftUI.Font.system(size: 13, weight: .medium).monospacedDigit()
        static let body         = SwiftUI.Font.system(size: 13, weight: .regular)
        static let bodyMedium   = SwiftUI.Font.system(size: 13, weight: .medium)
        static let caption      = SwiftUI.Font.system(size: 12, weight: .regular).monospacedDigit()
        static let micro        = SwiftUI.Font.system(size: 11, weight: .regular)
        static let microMono    = SwiftUI.Font.system(size: 11, weight: .regular).monospacedDigit()
    }

    // MARK: 涨跌配色（中国习惯：涨红跌绿；方向语义反转的指标另行处理）
    static func deltaColor(for delta: Double, inverted: Bool = false) -> Color {
        if abs(delta) < 0.000_001 { return flat }
        let positive = delta > 0
        let favorable = inverted ? !positive : positive
        return favorable ? up : down
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red:   Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue:  Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}
