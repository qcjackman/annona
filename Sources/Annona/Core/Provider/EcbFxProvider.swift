import Foundation

/// 欧洲央行参考汇率（经由 frankfurter.dev 转发）
///
/// A 级数据源：`api.frankfurter.dev/robots.txt` 为 `Allow: /`，
/// 底层是 ECB 每个工作日发布的官方参考汇率，公开可引用。
///
/// 实测（2026-11-27）：
/// ```
/// GET /v1/2026-11-20..?base=CNY&symbols=USD,EUR,JPY,HKD
/// {"base":"CNY","rates":{"2026-11-26":{"USD":0.15015,"EUR":0.13681,"JPY":23.912,"HKD":1.1767}, ...}}
/// ```
/// ECB 给的是「1 CNY = x 外币」，要取倒数才是「外币/人民币」。
/// 涨跌用**上一个发布日**的汇率算，不是本地缓存——这样任何时刻打开都正确。
struct EcbFxProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.usdCny, .eurCny, .jpyCny, .hkdCny]
    let ttl: TimeInterval = 6 * 3600      // 日频参考价，6 小时缓存足够

    private struct Symbol {
        let id: MetricID
        let code: String
        /// 100 JPY 报价需要 ×100
        let scale: Double
    }

    private let symbols: [Symbol] = [
        Symbol(id: .usdCny, code: "USD", scale: 1),
        Symbol(id: .eurCny, code: "EUR", scale: 1),
        Symbol(id: .jpyCny, code: "JPY", scale: 100),
        Symbol(id: .hkdCny, code: "HKD", scale: 1)
    ]

    private struct Payload: Decodable {
        let base: String
        /// date -> code -> rate
        let rates: [String: [String: Double]]
    }

    func fetch(context: FetchContext) async throws -> [Quote] {
        // 往回取 45 天：既够拿到两个发布日算涨跌，也够画一条 30 个交易日左右的曲线。
        // 45 天的数据量很小（每天 4 个汇率），不会拖慢刷新。
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        let start = formatter.string(from: context.now.addingTimeInterval(-45 * 86_400))

        let url = "https://api.frankfurter.dev/v1/\(start)..?base=CNY&symbols=USD,EUR,JPY,HKD"
        let body = try await HTTP.text(url, timeout: 15)
        guard let data = body.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw HTTP.Failure(url: url, status: nil, reason: "返回无法解析")
        }

        let dates = payload.rates.keys.sorted()
        guard dates.count >= 2, let latestKey = dates.last, let prevKey = dates.dropLast().last,
              let latest = payload.rates[latestKey],
              let previous = payload.rates[prevKey] else {
            throw HTTP.Failure(url: url, status: nil, reason: "发布日不足两个，无法计算涨跌")
        }

        var quotes: [Quote] = []
        for symbol in symbols {
            guard let latestRate = latest[symbol.code],
                  let prevRate = previous[symbol.code],
                  latestRate != 0, prevRate != 0 else {
                quotes.append(.unavailable(symbol.id))
                continue
            }
            let value = symbol.scale / latestRate
            let prevValue = symbol.scale / prevRate
            let change = value - prevValue
            let pct = prevValue == 0 ? 0 : change / prevValue * 100

            // 时间正序的序列，供详情页画曲线
            let series: [Double] = dates.compactMap { key in
                guard let rate = payload.rates[key]?[symbol.code], rate != 0 else { return nil }
                return symbol.scale / rate
            }

            quotes.append(Quote(
                id: symbol.id,
                value: value,
                change: change,
                changePct: pct,
                timestamp: formatter.date(from: latestKey) ?? context.now,
                fetchedAt: context.now,
                state: .live,
                series: series,
                seriesLabel: series.count > 1 ? "近 \(series.count) 个交易日" : nil
            ))
        }
        return quotes
    }
}
