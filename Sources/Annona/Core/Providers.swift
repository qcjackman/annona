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

/// 用固定种子的伪随机产生「看起来像真的」数据，让 UI 与状态机能先跑起来。
/// W2 换成 TianapiFuelProvider / JisuGoldProvider / SGEProvider。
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

            let threshold = spec.group == .finance ? 0.00001 : 0.005
            let state: QuoteState = abs(change) < threshold ? .nochange : .live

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

    // 与设计稿一致的样例值
    private static func baseValue(for id: MetricID) -> Double {
        switch id {
        case .fuel92:    return 7.98
        case .fuel95:    return 8.52
        case .fuel98:    return 9.32
        case .diesel0:   return 7.61
        case .fuelEvent: return 13
        case .au9999:    return 778.31
        case .jewelry:   return 956
        case .premium:   return 177.6
        case .autd:      return 778.69
        case .london:    return 3629.50
        case .cngoldEst: return 777.0
        case .usdCny:    return 6.6647
        case .eurCny:    return 7.3160
        case .jpyCny:    return 4.1859
        case .hkdCny:    return 0.8508
        case .lpr5y:     return 3.45
        }
    }

    /// 涨跌额，**必须带符号**。正值 = 涨，负值 = 跌。
    ///
    /// 2026-11-26 24:00 国内油价两连跌落地，92# 降 0.35 → 当前价 7.98，上期 8.33，
    /// 所以这里写 -0.35。曾经漏掉负号，导致面板把「降」显示成「涨」。
    private static func baseChange(for id: MetricID) -> Double {
        switch id {
        case .fuel92:   return -0.35
        case .fuel95:   return -0.37
        case .fuel98:   return -0.39
        case .diesel0:  return -0.36
        case .au9999:   return 12.46      // 对齐当日真实行情，便于与真源对比
        case .jewelry:  return -4
        case .premium:  return 0
        case .autd:     return 12.91
        case .london:   return 2.65
        case .cngoldEst: return 2.30
        case .usdCny:   return 0.0039
        case .eurCny:   return 0.0146
        case .jpyCny:   return 0.0038
        case .hkdCny:   return 0.0008
        case .lpr5y:    return 0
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
