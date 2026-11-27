import Foundation

/// 本省 92# 在全国 31 个省级行政区中的位置。
///
/// 这是「只做油价」之后才成立的功能：金价、汇率全国一个数，
/// 根本没有横向对比的余地；而油价各省差异能到 1.3 元（新疆 7.82 vs 海南 9.13），
/// 「我这儿贵不贵」是个真问题。
struct NationRank: Sendable {

    struct Entry: Sendable {
        let name: String
        let price: Double
    }

    /// 92# 价格从高到低排第几（1 = 全国最贵）
    let rankFromHigh: Int
    let total: Int
    /// 本省数据（可能为 nil：本省不在表里，例如新省份刚上线）
    let selfEntry: Entry?
    let lowest: Entry
    let highest: Entry

    var spread: Double { highest.price - lowest.price }
    var isCheapest: Bool { rankFromHigh == total }
    var isPriciest: Bool { rankFromHigh == 1 }

    /// 「比全国均价贵/便宜多少」
    let average: Double
    var deltaFromAverage: Double? {
        selfEntry.map { $0.price - average }
    }

    /// 从 31 省表算出本省位置
    static func compute(_ table: [SoyoujiaOilProvider.ProvincePrice], province: String) -> NationRank? {
        guard table.count > 1 else { return nil }
        let sorted = table.sorted { $0.price > $1.price }
        guard let high = sorted.first, let low = sorted.last else { return nil }

        let me = sorted.first { $0.name == province }
        let rank = me.map { entry in (sorted.firstIndex { $0.name == entry.name } ?? 0) + 1 } ?? 0
        let avg = table.map(\.price).reduce(0, +) / Double(table.count)

        return NationRank(rankFromHigh: rank,
                          total: sorted.count,
                          selfEntry: me.map { Entry(name: $0.name, price: $0.price) },
                          lowest: Entry(name: low.name, price: low.price),
                          highest: Entry(name: high.name, price: high.price),
                          average: avg)
    }
}
