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
        var isPending: Bool { result.contains("未公布") }
        var id: Date { date }
    }

    /// 抓取并解析调价日历
    static func fetchEntries() async throws -> [Entry] {
        let html = try await HTTP.text(endpoint, timeout: 20)
        let entries = parse(html)
        guard !entries.isEmpty else {
            throw HTTP.Failure(url: endpoint, status: nil, reason: "调价日历解析为空")
        }
        return entries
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

        guard let daysLeft else {
            var q = Quote.unavailable(.fuelEvent)
            q.note = note
            return q
        }

        return Quote(id: .fuelEvent,
                     value: Double(daysLeft),
                     change: nil,
                     changePct: nil,
                     timestamp: today,
                     fetchedAt: now,
                     state: .live,
                     note: note)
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
}
