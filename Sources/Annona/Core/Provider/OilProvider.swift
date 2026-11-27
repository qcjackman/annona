import Foundation

/// 搜油价 · 省级成品油零售价（主源）
///
/// ## 为什么换掉汽车之家
///
/// 2026-11-27 实测，汽车之家**滞后一整轮调价**：
///
/// | 省 | 汽车之家 | 发改委公告 | 差 |
/// |---|---|---|---|
/// | 北京 92# | 8.37 | **8.02** | 0.35 |
/// | 上海 92# | 8.33 | **7.98** | 0.35 |
/// | 江苏 92# | 8.34 | **7.99** | 0.35 |
///
/// 差值恒等于 11-26 24:00 那轮的降幅。更糟的是它的 `dateTime` 字段写的是当天日期
/// ——**日期新、价格旧**，比单纯的数据旧更容易误信。
///
/// ## 合法性
///
/// `robots.txt` 为 `User-agent: * / Allow: /`，仅禁 `/search/` 与 `/api/`，本页不在禁列 → A 级。
/// 与江苏省发改委 2026 年第 21 号公告逐项核对一致（92# 7.99 / 95# 8.49 / 0# 7.65）。
///
/// ## 附带的两个好处
///
/// 1. **涨跌幅度由数据源直接给出**（`92汽油 ↓ 0.35 7.98 元/升`），不必自己维护基线推算。
///    持平状态也明确标出，不需要靠「值没变」猜。
/// 2. **数据日期可读**（`数据更新于 2026-11-27`），能作为 `timestamp` 诚实展示。
struct SoyoujiaOilProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.fuel92, .fuel95, .fuel98, .diesel0]
    let ttl: TimeInterval = 3 * 3600

    static let base = "https://www.soyoujia.cn"
    static let sourceURL = "https://www.soyoujia.cn/"

    struct Card {
        let label: String
        let price: Double
        let change: Double?      // 已带符号；nil = 页面没给幅度
    }

    struct Page {
        let province: String
        let cards: [String: Card]     // key: "92" / "95" / "98" / "0"
        let dataDate: Date?
        /// 历次调价的各标号价格，按页面顺序（新 → 旧）
        let history: [[String: Double]]
    }

    // MARK: - 取数

    func fetch(context: FetchContext) async throws -> [Quote] {
        let slug = Self.slug(for: context.province)
        let url = "\(Self.base)/\(slug)"
        let html = try await HTTP.text(url, timeout: 20)
        guard let page = Self.parseProvince(html, province: context.province),
              !page.cards.isEmpty else {
            throw HTTP.Failure(url: url, status: nil,
                               reason: "未解析到「\(context.province)」的价格卡")
        }

        // 时间戳用**数据日期**，不让「抓取时间」冒充「数据时间」
        let stamp = page.dataDate ?? context.now

        func make(_ id: MetricID, _ key: String) -> Quote {
            guard let card = page.cards[key] else {
                var q = Quote.unavailable(id)
                q.isMock = false
                return q
            }
            let prev = card.change.map { card.price - $0 }
            let pct: Double? = {
                guard let change = card.change, let prev, prev != 0 else { return nil }
                return change / prev * 100
            }()
            // 历史序列：页面是「新 → 旧」，反转成时间正序
            let key = Self.cardKey(for: id)
            let series: [Double] = page.history.reversed().compactMap { $0[key] }

            return Quote(id: id,
                         value: card.price,
                         change: card.change,
                         changePct: pct,
                         timestamp: stamp,
                         fetchedAt: context.now,
                         state: card.change.map { abs($0) < 0.005 ? .nochange : .live } ?? .live,
                         series: series,
                         seriesLabel: series.count > 1 ? "近 \(series.count) 次调价" : nil)
        }

        return [make(.fuel92, "92"), make(.fuel95, "95"),
                make(.fuel98, "98"), make(.diesel0, "0")]
    }

    // MARK: - 解析

    static func parseProvince(_ html: String, province: String) -> Page? {
        let cards = parseCards(html)
        return Page(province: province, cards: cards,
                    dataDate: dataDate(html), history: parseHistory(html))
    }

    /// 每张卡形如：
    /// ```
    /// <div class="bg-paper rounded-[8px] p-[18px] flex flex-col gap-2">
    ///   <span class="text-[13px] ...">92汽油</span>
    ///   <span class="text-[#16A34A]">↓<span>0.35</span></span>
    ///   <span class="text-[30px] ...">7.98</span>
    /// ```
    /// 持平卡片没有涨跌 span → change 记为 0。
    static func parseCards(_ html: String) -> [String: Card] {
        // 必须**按卡片边界**分块，不能「非贪婪匹配到第一个价格」。
        //
        // 反例：新疆的 89# 是「-」（不供应），那张卡没有价格 span，
        // 非贪婪匹配会把 89 卡的 label 和 92 卡的价格缝在一起 →
        // 92# 的值被记到 89# 名下，92# 本身变 nil（实测新疆、黑龙江都是这个症状）。
        let blocks = cardBlocks(html)
        var out: [String: Card] = [:]

        for block in blocks {
            guard let label = firstGroup(block, pattern: #"text-\[13px\][^"]*">([^<]+)</span>"#),
                  let key = labelKey(label),
                  ["92", "95", "98", "0"].contains(key) else { continue }
            // 块内没有价格 = 该标号不供应，跳过；绝不能让它的价格取到下一张卡
            guard let priceRaw = firstGroup(block, pattern: #"text-\[30px\][^"]*">([\d.]+)</span>"#),
                  let price = Double(priceRaw) else { continue }

            var change: Double? = 0
            if let arrow = firstGroup(block, pattern: #">([↓↑])<span>([\d.]+)</span>"#),
               let amountRaw = firstGroup(block, pattern: #">[↓↑]<span>([\d.]+)</span>"#),
               let amount = Double(amountRaw) {
                change = arrow == "↓" ? -amount : amount
            }

            out[key] = Card(label: label, price: price, change: change)
        }
        return out
    }

    /// 按 `bg-paper rounded-[8px]` 卡片起点切块，每块到下一块起点为止
    private static func cardBlocks(_ html: String) -> [String] {
        let marker = #"<div class="bg-paper rounded-\[8px\]"#
        guard let regex = try? NSRegularExpression(pattern: marker) else { return [] }
        let ns = html as NSString
        let hits = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !hits.isEmpty else { return [] }

        return hits.enumerated().map { idx, hit in
            let start = hit.range.location
            let end = idx + 1 < hits.count ? hits[idx + 1].range.location : min(start + 2000, ns.length)
            return ns.substring(with: NSRange(location: start, length: end - start))
        }
    }

    /// `92汽油` → `92`；`0柴油` → `0`；`-10柴油` → `-10`
    static func labelKey(_ label: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(-?\d{1,2})\s*(汽油|柴油)$"#) else {
            return nil
        }
        let ns = label as NSString
        guard let m = regex.firstMatch(in: label, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// MetricID → 历史表列键
    static func cardKey(for id: MetricID) -> String {
        switch id {
        case .fuel92:  return "92"
        case .fuel95:  return "95"
        case .fuel98:  return "98"
        default:       return "0"
        }
    }

    /// 解析页面下方的历次调价表。
    ///
    /// 表头：`调价日期 | 89汽油 | 92汽油 | 95汽油 | 98汽油 | 0柴油 | -10柴油 | -20柴油 | -35柴油`
    /// 每格内是「价格 + 涨跌」两个 span，价格带 `tabular-nums`，涨跌带 `w-9 text-left`。
    ///
    /// 按**日期单元格**切分每一行，而不是按行 div——行 div 有嵌套，
    /// 用非贪婪匹配会把最后一行连后面的内容一起吞掉（实测最后一行拿到 30 个单元格）。
    static func parseHistory(_ html: String) -> [[String: Double]] {
        let datePattern = #"<div class="w-\[140px\][^"]*">(\d{4}-\d{2}-\d{2})</div>"#
        guard let regex = try? NSRegularExpression(pattern: datePattern) else { return [] }
        let ns = html as NSString
        let marks = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !marks.isEmpty else { return [] }

        let keys = ["89", "92", "95", "98", "0", "-10", "-20", "-35"]
        var out: [[String: Double]] = []

        for (idx, mark) in marks.enumerated() {
            let start = mark.range.location
            let end = idx + 1 < marks.count
                ? marks[idx + 1].range.location
                : min(start + 6000, ns.length)
            let row = ns.substring(with: NSRange(location: start, length: end - start))

            let cellPattern = #"<div class="flex-1[^"]*">(.*?)</div>"#
            guard let cellRegex = try? NSRegularExpression(pattern: cellPattern,
                                                           options: [.dotMatchesLineSeparators]) else { continue }
            let rowNS = row as NSString
            let cells = cellRegex.matches(in: row, range: NSRange(location: 0, length: rowNS.length))

            var map: [String: Double] = [:]
            for (i, key) in keys.enumerated() where i < cells.count {
                let cell = rowNS.substring(with: cells[i].range(at: 1))
                if let price = firstGroup(cell, pattern: #"tabular-nums">([\d.]+)<"#),
                   let value = Double(price) {
                    map[key] = value
                }
            }
            if !map.isEmpty { out.append(map) }
        }
        return out
    }

    /// 「数据更新于 2026-11-27（星期五）」
    static func dataDate(_ html: String) -> Date? {
        // 页面上是「数据更新于 <span>2026-11-27（星期五）</span>」，
        // 正则必须容忍中间的标签，否则永远匹配不到（曾因此静默回退到 now，
        // 而当天恰好就是数据日期，看起来「正常」，最难发现）。
        guard let raw = firstGroup(html, pattern: #"数据更新于[\s\S]{0,60}?(\d{4}-\d{2}-\d{2})"#) else {
            return nil
        }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.date(from: raw)
    }

    private static func firstGroup(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 全国 31 省横向对比

    /// 一个省的四个标号价格（某标号不供应时为 nil）
    struct ProvincePrices: Sendable {
        let name: String
        let p92: Double?
        let p95: Double?
        let p98: Double?
        let p0: Double?

        func price(for id: MetricID) -> Double? {
            switch id {
            case .fuel92:  return p92
            case .fuel95:  return p95
            case .fuel98:  return p98
            case .diesel0: return p0
            default:       return nil
            }
        }
    }

    /// 抓首页的全国 31 省价格表（92#）。
    ///
    /// 首页与省级页是两个 URL：首页给全国 31 行（71KB），省级页给单省的价格卡 + 历史（565KB）。
    /// 为了「本省在全国排第几」这一条，值得多这一次请求——这也是只有油价能做到的事，
    /// 金价汇率都是全国一个数，根本没有横向对比的余地。
    static func fetchNationTable() async throws -> [ProvincePrices] {
        let html = try await HTTP.text(base, timeout: 20)
        return parseNationTable(html)
    }

    static func parseNationTable(_ html: String) -> [ProvincePrices] {
        // 每行按 `<a href="/slug"` 切块，块内是「省名 + 8 个 flex-1 数值」
        let rowMarker = #"<a href="/[a-z]+"[^>]*>"#
        guard let rowRegex = try? NSRegularExpression(pattern: rowMarker) else { return [] }
        let ns = html as NSString
        let hits = rowRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !hits.isEmpty else { return [] }

        var out: [ProvincePrices] = []
        for (idx, hit) in hits.enumerated() {
            let start = hit.range.location
            let end = idx + 1 < hits.count ? hits[idx + 1].range.location : min(start + 2000, ns.length)
            let row = ns.substring(with: NSRange(location: start, length: end - start))

            guard let name = firstGroup(row, pattern: #"truncate">([^<]{2,10})</span>"#) else { continue }

            // 列序：89 / 92 / 95 / 98 / 0 / -10 / -20 / -35
            let cellPattern = #"flex-1 text-center[^"]*">([^<]*)</div>"#
            guard let cellRegex = try? NSRegularExpression(pattern: cellPattern) else { continue }
            let rowNS = row as NSString
            let cells = cellRegex.matches(in: row, range: NSRange(location: 0, length: rowNS.length))
            guard cells.count > 4 else { continue }

            func cell(_ i: Int) -> Double? {
                let raw = rowNS.substring(with: cells[i].range(at: 1)).trimmingCharacters(in: .whitespaces)
                return Double(raw)
            }
            guard let p92 = cell(1) else { continue }

            out.append(ProvincePrices(name: name,
                                      p92: p92,
                                      p95: cell(2),
                                      p98: cell(3),
                                      p0: cell(4)))
        }
        return out
    }

    // MARK: - 省份 → slug

    static func slug(for province: String) -> String {
        pinyin[province] ?? province
    }

    static let pinyin: [String: String] = [
        "北京": "beijing", "天津": "tianjin", "河北": "hebei", "山西": "shanxi",
        "内蒙古": "neimenggu", "辽宁": "liaoning", "吉林": "jilin", "黑龙江": "heilongjiang",
        "上海": "shanghai", "江苏": "jiangsu", "浙江": "zhejiang", "安徽": "anhui",
        "福建": "fujian", "江西": "jiangxi", "山东": "shandong", "河南": "henan",
        "湖北": "hubei", "湖南": "hunan", "广东": "guangdong", "广西": "guangxi",
        "海南": "hainan", "重庆": "chongqing", "四川": "sichuan", "贵州": "guizhou",
        "云南": "yunnan", "西藏": "xizang", "陕西": "shaanxi", "甘肃": "gansu",
        "青海": "qinghai", "宁夏": "ningxia", "新疆": "xinjiang"
    ]
}
