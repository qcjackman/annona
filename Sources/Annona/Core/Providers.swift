import Foundation

/// 抓取上下文
struct FetchContext: Sendable {
    var province: String
    var now: Date = .now
}

/// 所有数据源统一实现这个协议。新增一个数据源 = 新增一个 Provider + 在 Catalog 加 spec。
protocol QuoteProvider: Sendable {
    var metricIDs: [MetricID] { get }
    var ttl: TimeInterval { get }
    func fetch(context: FetchContext) async throws -> [Quote]
}

// MARK: - W1 假数据源

/// 演示数据。仅在 `useLiveData = false`（离线开发）时使用。
///
/// 数值对齐 2026-11-27 的真实行情，这样演示模式与真实模式看起来一致，
/// 也便于用 `--probe --mock` 做符号类错误的回归检查。
struct MockProvider: QuoteProvider {

    let metricIDs: [MetricID]
    let ttl: TimeInterval = 60

    init(metricIDs: [MetricID]) {
        self.metricIDs = metricIDs
    }

    func fetch(context: FetchContext) async throws -> [Quote] {
        try await Task.sleep(for: .milliseconds(120))

        var result: [Quote] = []
        for id in metricIDs {
            let spec = MetricCatalog.spec(id)
            let value = Self.baseValue(for: id)
            let change = Self.baseChange(for: id)          // 已带符号
            let prev = value - change
            let pct = prev == 0 ? 0 : change / prev * 100

            // 油价以 0.01 元/升为最小变动单位，低于半分钱就是「持平」
            let state: QuoteState = abs(change) < 0.005 ? .nochange : .live

            result.append(Quote(id: id,
                                value: value,
                                change: change,
                                changePct: pct,
                                timestamp: context.now.addingTimeInterval(-3600),
                                fetchedAt: context.now,
                                state: state,
                                series: Self.series(base: value, seed: Self.seed(of: id)),
                                isMock: true))
        }
        return result
    }

    /// 2026-11-27 北京的实际价格
    private static func baseValue(for id: MetricID) -> Double {
        switch id {
        case .fuel92:    return 8.02
        case .fuel95:    return 8.54
        case .fuel98:    return 10.04
        case .diesel0:   return 7.74
        case .fuelEvent: return 14
        }
    }

    /// 涨跌额，**必须带符号**。正值 = 涨，负值 = 跌。
    ///
    /// 2026-11-26 24:00 调价落地：92# 降 0.35（8.37 → 8.02）、95# 降 0.37、
    /// 0# 降 0.36。曾经漏掉负号，导致面板把「降」显示成「涨」。
    private static func baseChange(for id: MetricID) -> Double {
        switch id {
        case .fuel92:    return -0.35
        case .fuel95:    return -0.37
        case .fuel98:    return -0.37
        case .diesel0:   return -0.36
        case .fuelEvent: return 0
        }
    }

    private static func seed(of id: MetricID) -> Double {
        Double(id.rawValue.utf8.reduce(0) { $0 &+ Int($1) })
    }

    private static func series(base: Double, seed: Double) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(24)
        for i in 0..<24 {
            let t = Double(i)
            let wave = sin(t / 3.2 + seed) * 0.012
            let drift = Double(24 - i) * 0.0009
            out.append(base * (1.0 + wave - drift))
        }
        return out
    }
}
