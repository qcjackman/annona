import Foundation

/// 本省某个标号在全国 31 个省级行政区中的位置，并保留完整榜单。
///
/// 这是「只做油价」之后才成立的功能：金价、汇率全国一个数，
/// 根本没有横向对比的余地；而油价各省差异能到 1.3 元（新疆 7.82 vs 海南 9.13），
/// 「我这儿贵不贵」是个真问题。
struct NationRank: Sendable {

    struct Entry: Sendable, Identifiable {
        let name: String
        let price: Double
        var id: String { name }
    }

    /// 榜单对应哪个标号
    let metric: MetricID
    /// 从高到低排好的全部省份
    let sorted: [Entry]
    let selfEntry: Entry?
    let average: Double

    var total: Int { sorted.count }

    /// 从高到低排第几（1 = 全国最贵）
    var rankFromHigh: Int {
        guard let me = selfEntry else { return 0 }
        return (sorted.firstIndex { $0.name == me.name } ?? 0) + 1
    }

    var lowest: Entry? { sorted.last }
    var highest: Entry? { sorted.first }
    var spread: Double {
        guard let h = highest, let l = lowest else { return 0 }
        return h.price - l.price
    }

    var isCheapest: Bool { rankFromHigh == total }
    var isPriciest: Bool { rankFromHigh == 1 }

    /// 比全国均价贵（正）/ 便宜（负）多少
    var deltaFromAverage: Double? {
        selfEntry.map { $0.price - average }
    }

    static func compute(_ table: [SoyoujiaOilProvider.ProvincePrices],
                        province: String,
                        metric: MetricID = .fuel92) -> NationRank? {
        // 只保留该标号有报价的省（个别省不供应 98#）
        let entries: [Entry] = table.compactMap { row in
            guard let price = row.price(for: metric) else { return nil }
            return Entry(name: row.name, price: price)
        }
        guard entries.count > 1 else { return nil }

        let sorted = entries.sorted { $0.price > $1.price }
        let avg = entries.map(\.price).reduce(0, +) / Double(entries.count)
        return NationRank(metric: metric,
                          sorted: sorted,
                          selfEntry: sorted.first { $0.name == province },
                          average: avg)
    }
}
