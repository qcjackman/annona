import Foundation

/// 新浪财经 · 上海黄金交易所现货与延期
///
/// 实测（2026-11-27）：
/// ```
/// var hq_str_gds_AU9999="778.32,0,778.32,778.50,780.58,755.00,11:44:27,765.82,767.90,257462,40.00,639.00,2026-11-27,沪金99";
/// ```
/// 字段：[0]当前价 [2]买 [3]卖 [4]高 [5]低 [6]时间 [7]昨收 [8]今开 [9]成交量 [12]日期
///
/// 两个坑：
/// 1. 品种代码**必须全大写** `gds_AU9999`，小写返回空字符串
/// 2. 必须带 `Referer`，返回 GBK
struct SinaGoldProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.au9999, .autd]
    let ttl: TimeInterval = 60

    private static let base = "https://hq.sinajs.cn/list="
    private static let referer = "https://finance.sina.com.cn"

    struct Symbol {
        let id: MetricID
        let code: String
    }

    private let symbols: [Symbol] = [
        Symbol(id: .au9999, code: "gds_AU9999"),
        Symbol(id: .autd,   code: "gds_AUTD")
    ]

    func fetch(context: FetchContext) async throws -> [Quote] {
        let codes = symbols.map(\.code).joined(separator: ",")
        let body = try await HTTP.text(Self.base + codes, referer: Self.referer)

        var quotes: [Quote] = []
        for symbol in symbols {
            guard let fields = QuoteLine.fields(from: body, key: symbol.code),
                  let price = QuoteLine.double(fields, 0) else {
                quotes.append(.unavailable(symbol.id))
                continue
            }
            let prevClose = QuoteLine.double(fields, 7)
            var change: Double? = nil
            var pct: Double? = nil
            if let prev = prevClose, prev != 0 {
                change = price - prev
                pct = (price - prev) / prev * 100
            }

            quotes.append(Quote(
                id: symbol.id,
                value: price,
                change: change,
                changePct: pct,
                timestamp: context.now,
                fetchedAt: context.now,
                state: .live
            ))
        }
        return quotes
    }
}

/// 腾讯财经 · 国际金价（纽约黄金 / 伦敦金现）
///
/// 实测（2026-11-27）：
/// ```
/// v_hf_GC="3657.30,2.60,3656.10,3656.50,3664.60,3578.80,11:44:06,3564.60,3619.80,0,1,2,2026-11-27,纽约黄金";
/// ```
/// 字段：[0]当前价 [1]**涨跌额（已给出）** [4]高 [5]低 [6]时间 [8]今开 [12]日期 [13]品名
///
/// 注意：`[7]` 不是昨收（用 price − change 反推才对得上），所以这里直接用 [1]。
/// 无需 Referer，最省事的接口。
struct TencentGoldProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.london]
    let ttl: TimeInterval = 60

    private static let base = "https://qt.gtimg.cn/q="

    func fetch(context: FetchContext) async throws -> [Quote] {
        let body = try await HTTP.text(Self.base + "hf_GC")
        guard let fields = QuoteLine.fields(from: body, key: "hf_GC"),
              let price = QuoteLine.double(fields, 0) else {
            return [.unavailable(.london)]
        }
        let change = QuoteLine.double(fields, 1)
        let prev = change.map { price - $0 }
        let pct = prev.flatMap { $0 == 0 ? nil : (price - $0) / $0 * 100 }

        return [Quote(id: .london,
                      value: price,
                      change: change,
                      changePct: pct,
                      timestamp: context.now,
                      fetchedAt: context.now,
                      state: .live)]
    }
}

/// 上海黄金交易所官网分时（备用源）
///
/// `https://www.sge.com.cn/graph/quotations`
/// 返回 `{times:[], data:[], min, max, heyue, now, delaystr}`
/// **是延迟行情**（delaystr 比 now 晚约 3 分钟），只作 Sina 失败时的兜底；
/// 且不提供昨收，因此涨跌留空（不编造）。
struct SGEProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.au9999]
    let ttl: TimeInterval = 60

    private struct Payload: Decodable {
        let times: [String]
        let data: [String]
        let min: Double
        let max: Double
        let heyue: String
        let now: String
        let delaystr: String
    }

    func fetch(context: FetchContext) async throws -> [Quote] {
        let body = try await HTTP.text("https://www.sge.com.cn/graph/quotations")
        guard let data = body.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              !payload.data.isEmpty, !payload.times.isEmpty else {
            return [.unavailable(.au9999)]
        }

        // times 覆盖整个交易日（20:00 → 次日 15:30），未到的时刻填的是占位值。
        // 必须按 now 找到对应索引，直接取 data.last 会拿到收盘占位价（实测差 17 元）。
        let index = payload.times.firstIndex(of: payload.now) ?? (payload.data.count - 1)
        guard index < payload.data.count, let price = Double(payload.data[index]) else {
            return [.unavailable(.au9999)]
        }

        // 序列首点（20:00）即昨结算价，可作为涨跌基准
        let prevClose = payload.data.first.flatMap(Double.init)
        var change: Double? = nil
        var pct: Double? = nil
        if let prev = prevClose, prev != 0, index > 0 {
            change = price - prev
            pct = (price - prev) / prev * 100
        }

        return [Quote(id: .au9999,
                      value: price,
                      change: change,
                      changePct: pct,
                      timestamp: context.now,
                      fetchedAt: context.now,
                      state: .delayed,       // delaystr 比 now 晚，属延迟行情
                      series: payload.data.prefix(index + 1).compactMap(Double.init))]
    }
}
