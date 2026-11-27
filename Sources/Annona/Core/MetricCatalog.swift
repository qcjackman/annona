import Foundation

/// 指标清单。
///
/// **收敛说明（2026-11-27）**：产品从「生活行情看板」收敛为「只做油价」。
/// 金价、汇率、LPR 全部移除——它们各自都能单独做成一个产品，
/// 混在一起的结果是每个都停在"能看"的层面，谁都做不到好用。
///
/// 油价这块还有大量没挖的东西：全国 31 省横向对比、调价窗口预测、
/// 加油成本测算、历史分位、调价提醒。这些才是这个产品的立身之处。
///
/// 多指标版本完整保留在 git 提交 `1f8bd90`。
enum MetricCatalog {

    static let specs: [MetricSpec] = [
        MetricSpec(id: .fuel92, group: .energy, displayName: "92# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 3 * 3600, sourceName: "搜油价 · 省级发改委公告",
                   sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuel95, group: .energy, displayName: "95# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 3 * 3600, sourceName: "搜油价 · 省级发改委公告",
                   sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuel98, group: .energy, displayName: "98# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 3 * 3600, sourceName: "搜油价 · 省级发改委公告",
                   sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .diesel0, group: .energy, displayName: "0# 柴油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 3 * 3600, sourceName: "搜油价 · 省级发改委公告",
                   sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuelEvent, group: .energy, displayName: "调价窗口", unit: "天",
                   decimals: 0, scopeKind: .national, changeBasis: .previousCycle,
                   ttl: 2 * 3600, sourceName: "搜油价 · 调价日历",
                   sourceURL: "https://www.soyoujia.cn/tiaojia")
    ]

    static func spec(_ id: MetricID) -> MetricSpec {
        specs.first { $0.id == id } ?? specs[0]
    }

    /// 默认全展示——只有 5 项，没有"精简"的必要
    static let defaultVisible: [MetricID] = [.fuel92, .fuel95, .fuel98, .diesel0, .fuelEvent]

    /// 按分组切分。收敛后只有一个分组，保留是为了 UI 结构不用为"单组"写特例。
    static func grouped(_ ids: [MetricID]) -> [(MetricGroup, [MetricID])] {
        MetricGroup.allCases.compactMap { group in
            let items = ids.filter { spec($0).group == group }
            return items.isEmpty ? nil : (group, items)
        }
    }
}
