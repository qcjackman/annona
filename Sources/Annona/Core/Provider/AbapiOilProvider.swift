import Foundation

/// 今日油价 `youjia.abapi.cn` —— A 级备选源，仅在主源（搜油价）失败时补位。
///
/// ## 为什么能进 A 级
/// - `robots.txt`：`User-agent: * / Allow: /`，仅禁 `/admin/ /api/ /cron/ /mp-data/`，
///   有 sitemap 与 `Crawl-delay: 1` → 明确允许抓取公开页面。
/// - 无需 Key、免费、一条 curl 可达（省级页 23 KB 静态 HTML，UTF-8）。
/// - 与主源逐项核对一致（北京/上海/海南/新疆四标号全等），同源国家发改委公告。
/// 实测记录见 `docs/数据源实测.md`。
///
/// ## 只取什么、不取什么
/// - ✅ 取四个标号**当前价格**（静态 HTML 的 `.price-card-value`），用于主源失败时补位。
/// - ❌ 不取「更新时间」当数据生效日——那是每日刷新时刻（12-01），不是调价生效日（11-27）。
///   `timestamp` 由调用方传入的最近调价日推导，避免重犯「抓取时间冒充数据时间」的错误。
/// - ❌ 不取涨跌幅度——页面没有该字段，留 nil 让 UI 显示「—」。
/// - ❌ 不取历史调价表——那是 JS 用 `chartData` 渲染的，静态 HTML 拿不到，违反「可直接访问」纪律。
/// - ❌ 不取全国表——首页表格漏了陕西（只有 30 省），31 省榜仍用主源。
struct AbapiOilProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.fuel92, .fuel95, .fuel98, .diesel0]
    let ttl: TimeInterval = 3 * 3600

    static let base = "https://youjia.abapi.cn"
    static let sourceURL = "https://youjia.abapi.cn/"

    /// 数据生效日（最近调价日）。由 AppState 在拿日历后注入，
    /// 不用页面自带的「更新时间」（那是刷新时刻，不是生效日）。
    var effectiveDate: Date = .now

    func fetch(context: FetchContext) async throws -> [Quote] {
        let slug = Self.slug(for: context.province)
        let url = "\(Self.base)/p/\(slug)"
        let html = try await HTTP.text(url, timeout: 15)
        guard let prices = Self.parsePrices(html), !prices.isEmpty else {
            throw HTTP.Failure(url: url, status: nil, reason: "未解析到「\(context.province)」的价格卡")
        }

        func make(_ id: MetricID, _ key: String) -> Quote {
            guard let value = prices[key] else { return .unavailable(id) }
            return Quote(id: id,
                         value: value,
                         change: nil,        // 该源无涨跌幅，诚实留空
                         changePct: nil,
                         timestamp: effectiveDate,
                         fetchedAt: context.now,
                         state: .live,
                         series: [],          // 无静态历史，不伪造曲线
                         seriesLabel: nil,
                         sourceOverride: "今日油价 · abapi.cn（备用源）")
        }

        return [make(.fuel92, "92"), make(.fuel95, "95"),
                make(.fuel98, "98"), make(.diesel0, "0")]
    }

    // MARK: - 解析

    /// 省级页的四个价格卡是规整的静态 HTML：
    /// ```
    /// <div class="price-card">
    ///   <div class="price-card-label">92号汽油</div>
    ///   <div class="price-card-value">8.02</div>
    ///   <div class="price-card-unit">元/升</div>
    /// </div>
    /// ```
    /// 按 label→value 成对解析，不从整页做非贪婪匹配（避免跨卡片串值）。
    static func parsePrices(_ html: String) -> [String: Double]? {
        let pattern = #"<div class="price-card-label">([^<]+)</div>\s*<div class="price-card-value">([\d.]+)</div>"#
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }

        var out: [String: Double] = [:]
        for m in matches where m.numberOfRanges >= 3 {
            let label = ns.substring(with: m.range(at: 1))
            guard let key = labelKey(label),
                  let value = Double(ns.substring(with: m.range(at: 2))) else { continue }
            out[key] = value
        }
        return out.isEmpty ? nil : out
    }

    /// `92号汽油` → `92`；`0号柴油` → `0`
    static func labelKey(_ label: String) -> String? {
        let pattern = #"^(\d{1,2})号(汽油|柴油)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = label as NSString
        guard let m = regex.firstMatch(in: label, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    // MARK: - 省份 → slug

    /// 与主源的拼音表不同：本站陕西是 `shanxi1`（山西占 `shanxi`），需单独映射。
    static func slug(for province: String) -> String {
        slugs[province] ?? province
    }

    static let slugs: [String: String] = [
        "北京": "beijing", "天津": "tianjin", "河北": "hebei", "山西": "shanxi",
        "内蒙古": "neimenggu", "辽宁": "liaoning", "吉林": "jilin", "黑龙江": "heilongjiang",
        "上海": "shanghai", "江苏": "jiangsu", "浙江": "zhejiang", "安徽": "anhui",
        "福建": "fujian", "江西": "jiangxi", "山东": "shandong", "河南": "henan",
        "湖北": "hubei", "湖南": "hunan", "广东": "guangdong", "广西": "guangxi",
        "海南": "hainan", "重庆": "chongqing", "四川": "sichuan", "贵州": "guizhou",
        "云南": "yunnan", "西藏": "xizang", "陕西": "shanxi1", "甘肃": "gansu",
        "青海": "qinghai", "宁夏": "ningxia", "新疆": "xinjiang"
    ]
}
