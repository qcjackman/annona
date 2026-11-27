import Foundation

/// Gold API · 伦敦金现（XAU/USD）
///
/// A 级数据源：`gold-api.com/robots.txt` 为 `Allow: /`，
/// 站点自述「FREE Gold, Silver and Crypto Price API」，即专门面向程序提供的免费接口。
///
/// 实测（2026-11-27）：
/// ```
/// GET https://api.gold-api.com/price/XAU
/// {"symbol":"XAU","name":"Gold","price":3629.5,"currency":"USD","updatedAt":"2026-11-27T03:58:49Z"}
/// ```
/// 只给当前价，没有昨收。所以涨跌由本地「日内基准」算（当天首次观测价），
/// 详情页会标「日内」以免与「较昨收」混淆。
struct GoldApiProvider: QuoteProvider {

    let metricIDs: [MetricID] = [.london]
    let ttl: TimeInterval = 60

    private static let endpoint = "https://api.gold-api.com/price/XAU"

    private struct Payload: Decodable {
        let symbol: String
        let price: Double
        let updatedAt: String
    }

    func fetch(context: FetchContext) async throws -> [Quote] {
        let body = try await HTTP.text(Self.endpoint, timeout: 10)
        guard let data = body.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.price.isFinite else {
            return [.unavailable(.london)]
        }

        let stamp = ISO8601DateFormatter().date(from: payload.updatedAt) ?? context.now

        return [Quote(id: .london,
                      value: payload.price,
                      change: nil,          // 由 AppState 的日内基准补
                      changePct: nil,
                      timestamp: stamp,
                      fetchedAt: context.now,
                      state: .live)]
    }
}
