import Foundation

/// 调价窗口 —— 从搜油价的调价日历取真实日期
///
/// ## 为什么必须是真的
///
/// 之前这里硬编码 `2026-12-10`，实际是 **2026-12-11**。差一天不算大事，
/// 但这是「倒计时」类指标的全部价值所在——差一天等于差一天的意义。
/// 而且油价刚出过一次「数据滞后」事故，同一个错误不该犯两次。
///
/// ## 数据形态
///
/// 页面 `tiaojia` 的表格去标签后是干净的三元组：
/// ```
/// 2026-12-25|周五|未公布
/// 2026-12-11|周五|未公布
/// 2026-11-27|周五|汽油每吨下跌440元,柴油每吨下跌425元
/// 2026-11-13|周五|汽油每吨下跌645元,柴油每吨下跌625元
/// 2026-10-16|周五|不作调整
/// ```
///
/// - 第一个「未公布」= 下次窗口
/// - 最后一个「已公布」= 上次调价及结果
///
/// ## 不做的事
///
/// **不把「元/吨」折算成「元/升」。** 发改委的吨升换算系数不公开
/// （440 元/吨实际对应 92# 约 0.35 元/升，简单除 1379 只能得到 0.32），
/// 自己折算就是编造精度。界面直接给「汽油↓440 元/吨」，这是公告原文。
enum FuelCalendar {

    static let endpoint = "https://www.soyoujia.cn/tiaojia"

    struct Entry: Sendable, Identifiable {
        let date: Date
        let weekday: String        // 周五 / 周六
        let result: String         // 未公布 / 不作调整 / 汽油每吨下跌440元,...
        /// 来源标记：nil = 主源（搜油价），非 nil = 备源显示名。
        /// 用于在详情页诚实标注数据实际来自哪家，不冒用主源署名。
        var sourceOverride: String? = nil
        var isPending: Bool { result.contains("未公布") }
        var id: Date { date }
    }

    /// 抓取并解析调价日历（主源）。
    static func fetchEntries() async throws -> [Entry] {
        let html = try await HTTP.text(endpoint, timeout: 20)
        let entries = parse(html)
        guard !entries.isEmpty else {
            throw HTTP.Failure(url: endpoint, status: nil, reason: "调价日历解析为空")
        }
        return entries
    }

    /// 双源抓取：主源失败或结果不完整时，用备源尽力补全。
    ///
    /// 两个备源分工不同（实测见 docs/数据源实测.md）：
    /// - **ttyjw** 有历史与幅度，但没有「下次调价」；
    /// - **小熊油耗** 有上次/下次日期与倒计时，但没有幅度。
    /// 合并后与主源同构；任一备源单活也能尽力补一部分，缺的部分留空、不编造。
    static func fetchEntriesWithFallback() async throws -> [Entry] {
        var entries: [Entry] = []
        var lastError: Error?

        // 诊断开关：ANNONA_CALENDAR_FALLBACK_ONLY=1 时跳过主源，验证备源是否完整。
        let skipPrimary = ProcessInfo.processInfo.environment["ANNONA_CALENDAR_FALLBACK_ONLY"] == "1"
        if !skipPrimary {
            do {
                entries = try await fetchEntries()
            } catch {
                lastError = error
            }
        }

        // 主源完整（既有已公布也有未公布）就直接用，省两次请求。
        let hasPublished = entries.contains { !$0.isPending }
        let hasPending = entries.contains { $0.isPending }
        guard !(hasPublished && hasPending) else { return entries }

        // 备源 A：ttyjw —— 历史 + 幅度
        if !hasPublished, let hist = try? await fetchTtyjwEntries(), !hist.isEmpty {
            entries = merge(entries, with: hist)
        }
        // 备源 B：小熊 —— 下次日期
        if !entries.contains(where: { $0.isPending }),
           let next = try? await fetchXiongNextEntry() {
            entries = merge(entries, with: [next])
        }

        if entries.isEmpty {
            throw lastError ?? HTTP.Failure(url: endpoint, status: nil, reason: "调价日历主备源均不可用")
        }
        return entries
    }

    /// 按日期合并，主源已有的日期优先（不覆盖主源结果）。
    static func merge(_ base: [Entry], with extra: [Entry]) -> [Entry] {
        var map: [Date: Entry] = [:]
        for e in base { map[e.date] = e }
        for e in extra where map[e.date] == nil { map[e.date] = e }
        return map.values.sorted { $0.date > $1.date }
    }

    /// 由日历算出「倒计时 + 上次结果」这一条指标
    static func makeQuote(_ entries: [Entry], now: Date) -> Quote {
        let cal = Calendar(identifier: .gregorian)
        // 以「日」为单位比较，避免时刻差异导致当天被判成未来
        let today = cal.startOfDay(for: now)

        // 下次窗口必须是「未公布」的。
        // 只看 date >= today 会把「今天刚生效的那一轮」也当成下次（倒计时变 0 天），
        // 这是实测踩到的错：11-27 当天，日历第一行仍是 11-27 已公布的结果。
        let next = entries
            .filter { $0.isPending && $0.date >= today }
            .sorted { $0.date < $1.date }
            .first
            ?? entries
                .filter { $0.date > today }
                .sorted { $0.date < $1.date }
                .first
        let last = entries
            .filter { $0.date <= today && !$0.isPending }
            .sorted { $0.date > $1.date }
            .first

        let daysLeft = next.map {
            max(0, cal.dateComponents([.day], from: today, to: $0.date).day ?? 0)
        }

        // 备注：把「下次哪天」和「上次降了多少」一次说清，倒计时才有上下文
        var parts: [String] = []
        if let next {
            parts.append("下次 \(mmdd(next.date)) \(next.weekday)")
        }
        if let last {
            parts.append("上次 \(mmdd(last.date)) \(shortResult(last.result))")
        }
        let note = parts.isEmpty ? nil : parts.joined(separator: " · ")

        // 来源标记：取「上次调价」条目的来源（最有代表性）；若无上次记录则取任意条目的。
        // 这样只用备源时，详情页会诚实显示「天天油价网 · ttyjw.com（备用源）」。
        let source = last?.sourceOverride
            ?? next?.sourceOverride
            ?? entries.first?.sourceOverride

        guard let daysLeft else {
            var q = Quote.unavailable(.fuelEvent)
            q.note = note
            q.sourceOverride = source
            return q
        }

        return Quote(id: .fuelEvent,
                     value: Double(daysLeft),
                     change: nil,
                     changePct: nil,
                     timestamp: today,
                     fetchedAt: now,
                     state: .live,
                     note: note,
                     sourceOverride: source)
    }

    /// 已发生的调价记录，新 → 旧
    static func history(_ entries: [Entry], now: Date) -> [Entry] {
        let today = Calendar(identifier: .gregorian).startOfDay(for: now)
        return entries
            .filter { $0.date <= today && !$0.isPending }
            .sorted { $0.date > $1.date }
    }

    // MARK: - 解析

    static func parse(_ html: String) -> [Entry] {
        // 标签换成 `|` 再压缩，得到 `日期|周几|结果` 的纯文本
        let plain = html
            .replacingOccurrences(of: "<[^>]+>", with: "|", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\|(?:\\s*\\|)+", with: "|", options: .regularExpression)

        let pattern = #"(\d{4}-\d{2}-\d{2})\|(周[一二三四五六日])\|([^|]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = plain as NSString

        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")

        var out: [Entry] = []
        var seen = Set<String>()
        for m in regex.matches(in: plain, range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges == 4 else { continue }
            let raw = ns.substring(with: m.range(at: 1))
            guard !seen.contains(raw), let date = f.date(from: raw) else { continue }
            seen.insert(raw)
            out.append(Entry(date: date,
                             weekday: ns.substring(with: m.range(at: 2)),
                             result: ns.substring(with: m.range(at: 3))
                                .trimmingCharacters(in: .whitespaces)))
        }
        return out
    }

    /// `汽油每吨下跌440元,柴油每吨下跌425元` → `汽油↓440 元/吨`
    static func shortResult(_ raw: String) -> String {
        if raw.contains("不作调整") { return "搁浅" }
        let pattern = #"(汽油|柴油)每吨(上涨|下跌)(\d+)元"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return raw }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        for m in matches where m.numberOfRanges == 4 {
            let fuel = ns.substring(with: m.range(at: 1))
            let dir = ns.substring(with: m.range(at: 2)) == "上涨" ? "↑" : "↓"
            let amount = ns.substring(with: m.range(at: 3))
            // 只保留汽油，柴油对普通车主不关心，避免一行太长
            if fuel == "汽油" { parts.append("汽油\(dir)\(amount) 元/吨") }
        }
        return parts.isEmpty ? raw : parts.joined(separator: " ")
    }

    static func mmdd(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }

    // MARK: - 备源 A：ttyjw.com（历史 + 幅度）

    static let ttyjwEndpoint = "https://www.ttyjw.com/tiaozheng/"

    /// 解析 ttyjw 的历史调价表。表格列：
    /// `排名 | 调整日期 | 汽油价格 | 汽油涨跌 | 柴油价格 | 柴油涨跌`
    /// 涨跌形如 `-440`（负）或 `+ 345`（正，符号与数字间有空格）。
    /// 转成与主源同构的 `result` 文案（"汽油每吨下跌440元,柴油每吨下跌425元"），
    /// 这样 shortResult / history 都能直接复用，不必为备源写第二套渲染。
    static func fetchTtyjwEntries() async throws -> [Entry] {
        let html = try await HTTP.text(ttyjwEndpoint, timeout: 20)
        let entries = parseTtyjw(html)
        guard !entries.isEmpty else {
            throw HTTP.Failure(url: ttyjwEndpoint, status: nil, reason: "ttyjw 调价历史解析为空")
        }
        return entries
    }

    static func parseTtyjw(_ html: String) -> [Entry] {
        guard let rowRegex = try? NSRegularExpression(pattern: #"<tr>(.*?)</tr>"#,
                                                      options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = html as NSString
        let f = dateFormatter()
        var out: [Entry] = []

        for m in rowRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let row = ns.substring(with: m.range(at: 1))
            guard let dateStr = firstGroup(row, pattern: #"(\d{4}-\d{2}-\d{2})"#),
                  let date = f.date(from: dateStr) else { continue }
            // 单元格：[0]排名 [1]日期 [2]汽油价 [3]汽油涨跌 [4]柴油价 [5]柴油涨跌
            let cells = allGroups(row, pattern: #"<td[^>]*>(.*?)</td>"#)
            guard cells.count >= 6,
                  let gas = changeValue(cells[3]),
                  let diesel = changeValue(cells[5]) else { continue }

            out.append(Entry(date: date,
                             weekday: weekdayName(date),
                             result: Self.resultText(gas: gas, diesel: diesel),
                             sourceOverride: "天天油价网 · ttyjw.com（备用源）"))
        }
        return out
    }

    /// 涨跌值 → 主源同构文案。0 视为搁浅。
    static func resultText(gas: Int, diesel: Int) -> String {
        if gas == 0 && diesel == 0 { return "不作调整" }
        func part(_ name: String, _ v: Int) -> String {
            v == 0 ? "\(name)每吨不作调整"
                   : "\(name)每吨\(v > 0 ? "上涨" : "下跌")\(abs(v))元"
        }
        return "\(part("汽油", gas)),\(part("柴油", diesel))"
    }

    /// 从涨跌单元格里取出带符号整数：`-440 (-4.77%)` → -440，`+ 345 (+3.35%)` → 345，
    /// 搁浅行 `0 (0%)` → 0（无符号即正/零）。
    static func changeValue(_ cell: String) -> Int? {
        // 去掉括号里的百分比，避免把 -4.77 当成主体
        let withoutPct = cell.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
        // 符号可选（搁浅时是纯 0），数字必须有
        guard let regex = try? NSRegularExpression(pattern: #"([+-])?\s*(\d+)"#) else { return nil }
        let ns = withoutPct as NSString
        guard let match = regex.firstMatch(in: withoutPct, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3 else { return nil }
        let signRange = match.range(at: 1)
        let sign = signRange.location == NSNotFound ? "+" : ns.substring(with: signRange)
        let num = ns.substring(with: match.range(at: 2))
        guard let value = Int(num) else { return nil }
        return sign == "-" ? -value : value
    }

    // MARK: - 备源 B：小熊油耗（下次日期）

    static let xiongEndpoint = "https://www.xiaoxiongyouhao.com/fprice/"

    /// 解析小熊油耗的「下次调价：MM-DD」提示，造一个 pending 条目。
    /// 它只给日期不给幅度，所以 result 固定为「未公布」（与主源一致）。
    static func fetchXiongNextEntry() async throws -> Entry? {
        let html = try await HTTP.text(xiongEndpoint, timeout: 20)
        return parseXiongNext(html)
    }

    static func parseXiongNext(_ html: String) -> Entry? {
        guard let mmdd = firstGroup(html, pattern: #"下次调价：<b>(\d{1,2}-\d{1,2})</b>"#) else { return nil }
        // 页面只给 MM-DD，需补年份。用 yyyy-MM-dd 解析（不是 MM-dd），否则拼上年的字符串解析失败。
        let f = dateFormatter()          // dateFormat = yyyy-MM-dd
        let now = Date()
        let tz = TimeZone(identifier: "Asia/Shanghai")!
        let year = Calendar.current.dateComponents(in: tz, from: now).year ?? 2026
        guard let monthDay = f.date(from: "\(year)-\(mmdd)") else { return nil }
        var date = monthDay
        // 若解析出的日期早于今天 30 天以上，说明是明年的时间
        if date.timeIntervalSince(now) < -30 * 24 * 3600 {
            if let nextYear = f.date(from: "\(year + 1)-\(mmdd)") { date = nextYear }
        }
        return Entry(date: Calendar.current.startOfDay(for: date),
                     weekday: weekdayName(date),
                     result: "未公布",
                     sourceOverride: "小熊油耗 · xiaoxiongyouhao.com（备用源）")
    }

    // MARK: - 工具

    private static func dateFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f
    }

    static func weekdayName(_ date: Date) -> String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let idx = Calendar(identifier: .gregorian).component(.weekday, from: date) - 1
        return names[max(0, min(6, idx))]
    }

    private static func firstGroup(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func allGroups(_ text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }
}
