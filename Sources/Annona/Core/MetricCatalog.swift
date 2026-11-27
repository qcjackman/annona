import Foundation

/// 指标清单。与 docs/指标体系规格.md 逐条对应——改这里必须同步改文档。
enum MetricCatalog {

    static let specs: [MetricSpec] = [
        // 能源
        MetricSpec(id: .fuel92, group: .energy, displayName: "92# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 6 * 3600, sourceName: "搜油价 · 省级发改委公告", sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuel95, group: .energy, displayName: "95# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 6 * 3600, sourceName: "搜油价 · 省级发改委公告", sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuel98, group: .energy, displayName: "98# 汽油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 6 * 3600, sourceName: "搜油价 · 省级发改委公告", sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .diesel0, group: .energy, displayName: "0# 柴油", unit: "元/升",
                   decimals: 2, scopeKind: .province, changeBasis: .previousCycle,
                   ttl: 6 * 3600, sourceName: "搜油价 · 省级发改委公告", sourceURL: "https://www.soyoujia.cn/"),
        MetricSpec(id: .fuelEvent, group: .energy, displayName: "调价窗口", unit: "天",
                   decimals: 0, scopeKind: .national, changeBasis: .previousCycle,
                   ttl: 2 * 3600, sourceName: "搜油价 · 调价日历", sourceURL: "https://www.soyoujia.cn/tiaojia"),

        // 贵金属
        MetricSpec(id: .au9999, group: .metal, displayName: "Au99.99", unit: "元/克",
                   decimals: 2, scopeKind: .national, changeBasis: .previousSession,
                   ttl: 60, sourceName: "上海黄金交易所", sourceURL: "https://www.sge.com.cn/"),
        MetricSpec(id: .jewelry, group: .metal, displayName: "足金饰品", unit: "元/克",
                   decimals: 0, scopeKind: .national, changeBasis: .previousListing,
                   ttl: 3600, sourceName: "品牌挂牌", sourceURL: nil),
        MetricSpec(id: .premium, group: .metal, displayName: "金饰溢价", unit: "元/克",
                   decimals: 1, scopeKind: .national, changeBasis: .previousSession,
                   ttl: 3600, sourceName: "本地计算", sourceURL: nil, isDerived: true),
        // 秒级活跃品种：与 Au99.99 组成「现货 + 延期」对照
        MetricSpec(id: .autd, group: .metal, displayName: "黄金延期 T+D", unit: "元/克",
                   decimals: 2, scopeKind: .national, changeBasis: .previousSession,
                   ttl: 60, sourceName: "上海黄金交易所", sourceURL: "https://www.sge.com.cn/"),
        // 内外盘对照：美元/盎司
        MetricSpec(id: .london, group: .metal, displayName: "伦敦金", unit: "USD/oz",
                   decimals: 2, scopeKind: .national, changeBasis: .previousSession,
                   ttl: 60, sourceName: "Gold API", sourceURL: "https://gold-api.com/"),
        // 用 A 级源折算人民币金价：XAU/USD × USD/CNY ÷ 31.1035
        MetricSpec(id: .cngoldEst, group: .metal, displayName: "折算金价", unit: "元/克",
                   decimals: 2, scopeKind: .national, changeBasis: .previousSession,
                   ttl: 60, sourceName: "伦敦金 × 央行汇率",
                   sourceURL: "https://gold-api.com/", isDerived: true),

        // 金融
        // 注意：这是「即期汇率」，不是「人民币中间价」（见 指标体系规格 §8.1）
        MetricSpec(id: .usdCny, group: .finance, displayName: "美元 / 人民币", unit: "",
                   decimals: 4, scopeKind: .national, changeBasis: .previousSession,
                   direction: .inverted, ttl: 300, sourceName: "欧洲央行 · 参考汇率", sourceURL: "https://frankfurter.dev/"),
        MetricSpec(id: .eurCny, group: .finance, displayName: "欧元 / 人民币", unit: "",
                   decimals: 4, scopeKind: .national, changeBasis: .previousSession,
                   direction: .inverted, ttl: 300, sourceName: "欧洲央行 · 参考汇率", sourceURL: "https://frankfurter.dev/"),
        MetricSpec(id: .jpyCny, group: .finance, displayName: "100日元 / 人民币", unit: "",
                   decimals: 4, scopeKind: .national, changeBasis: .previousSession,
                   direction: .inverted, ttl: 300, sourceName: "欧洲央行 · 参考汇率", sourceURL: "https://frankfurter.dev/"),
        MetricSpec(id: .hkdCny, group: .finance, displayName: "港元 / 人民币", unit: "",
                   decimals: 4, scopeKind: .national, changeBasis: .previousSession,
                   direction: .inverted, ttl: 300, sourceName: "欧洲央行 · 参考汇率", sourceURL: "https://frankfurter.dev/"),
        MetricSpec(id: .lpr5y, group: .finance, displayName: "5 年期以上 LPR", unit: "%",
                   decimals: 2, scopeKind: .national, changeBasis: .previousMonth,
                   ttl: 24 * 3600, sourceName: "全国银行间同业拆借中心", sourceURL: "http://www.pbc.gov.cn/")
    ]

    static func spec(_ id: MetricID) -> MetricSpec {
        specs.first { $0.id == id } ?? specs[0]
    }

    /// MVP 默认展示：能源 4 + 调价，贵金属 3（现货 / 延期 / 伦敦金），金融 2
    /// 注：金饰饰品与金饰溢价因数据源不符合「无需 key、可直接访问」纪律，暂不进入默认列表，
    /// spec 仍然保留，等有合格数据源再接回（见 docs/数据源实测.md）
    static let defaultVisible: [MetricID] = [
        .fuel92, .fuel95, .fuel98, .diesel0, .fuelEvent,
        .london, .cngoldEst,
        .usdCny, .eurCny, .jpyCny, .hkdCny
    ]

    /// 按分组切分，保持组内顺序
    static func grouped(_ ids: [MetricID]) -> [(MetricGroup, [MetricID])] {
        MetricGroup.allCases.compactMap { group in
            let items = ids.filter { spec($0).group == group }
            return items.isEmpty ? nil : (group, items)
        }
    }
}
