import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {

    /// 单例：App 与 AppDelegate 都要用（启动时就要开始刷新菜单栏，不能等面板打开）
    static let shared = AppState()

    // MARK: 数据
    @Published private(set) var quotes: [MetricID: Quote] = [:]
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastFailure: String?

    /// 是否接入真实数据源。false 时全部走 Mock（离线开发用）
    @Published var useLiveData: Bool = true

    // MARK: 配置（W1 直接落在 UserDefaults，W2 迁到配置文件）
    @Published var province: String = "上海" {
        didSet { defaults.set(province, forKey: "province") }
    }
    @Published var visibleMetricIDs: [MetricID] = MetricCatalog.defaultVisible
    @Published var pinnedIDs: [MetricID] = [.fuel92, .cngoldEst, .usdCny]

    // MARK: 导航
    @Published var selectedMetric: MetricID?

    // MARK: 轮播
    @Published private(set) var rotationIndex: Int = 0
    @Published var rotationPaused: Bool = false
    @Published var rotationInterval: TimeInterval = 4

    private var rotationTask: Task<Void, Never>?
    /// 显式绑定 bundle id 对应的域。
    ///
    /// `UserDefaults.standard` 在 .app 里运行时等价于本 App 的域，
    /// 但直接用 `--dump-label` / `--probe` 跑裸二进制时，域会变成别的，
    /// 读不到用户设置（曾导致命令行验证一直用的是默认省「上海」，与界面不符）。
    private let defaults = UserDefaults(suiteName: "com.shaun.annona") ?? .standard

    /// 是否启用交易所官方牌价（上金所 Au99.99 / Au(T+D)）。
    ///
    /// 默认 **关闭**：上金所行情属交易所授权商品，我们用的接口没有明确授权声明（B 级）。
    /// 用户可自行开启，风险自担；默认路径全部走 A 级源。
    @Published var useExchangeGold: Bool = UserDefaults(suiteName: "com.shaun.annona")?.bool(forKey: "useExchangeGold") ?? false {
        didSet {
            defaults.set(useExchangeGold, forKey: "useExchangeGold")
            Task { await refresh(force: true) }
        }
    }

    /// 已接入真实数据源的指标；其余走 Mock
    private var liveMetricIDs: Set<MetricID> {
        var set: Set<MetricID> = [
            .fuel92, .fuel95, .fuel98, .diesel0, .fuelEvent, .fuelEvent,
            .london, .cngoldEst,
            .usdCny, .eurCny, .jpyCny, .hkdCny
        ]
        if useExchangeGold {
            set.formUnion([.au9999, .autd])
        }
        return set
    }

    init() {
        // 只接受 31 个省级行政区里的名字：旧版本可能存过不规范的值，
        // 直接拿去做 slug 会拼出一个 404 的 URL，表现为油价永远加载失败
        if let saved = defaults.string(forKey: "province"), Province.isValid(saved) {
            province = saved
        }
        loadCache()
    }

    // MARK: - 本地缓存（stale-while-revalidate）

    /// 上次成功刷新的结果落盘，启动时先渲染再联网。
    ///
    /// 没有它的话，冷启动到首个真实数据到位之间有 4–6 秒空窗（油价页有 565 KB），
    /// 菜单栏会先显示 `92# —`，看起来像坏了。用户已经为此提过一次。
    private let cacheKey = "quoteCache"

    private func loadCache() {
        guard let data = defaults.data(forKey: cacheKey),
              let list = try? JSONDecoder().decode([Quote].self, from: data),
              !list.isEmpty else { return }
        quotes = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        lastRefresh = list.map(\.fetchedAt).max()
    }

    private func saveCache() {
        let list = Array(quotes.values)
        guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else { return }
        defaults.set(data, forKey: cacheKey)
    }

    // MARK: - Provider 装配

    private func providers() -> [QuoteProvider] {
        guard useLiveData else {
            return [MockProvider(metricIDs: MetricID.allCases)]
        }
        // 默认全部 A 级源（robots 明确允许 / 政府公开信息）
        var list: [QuoteProvider] = [
            SoyoujiaOilProvider(),   // 省级油价 ×4      A 级（已验证与发改委公告一致）
            FuelEventProvider(),     // 调价日历         A 级
            FuelEventProvider(),     // 调价日历         A 级
            GoldApiProvider(),       // 伦敦金 XAU/USD   A 级
            EcbFxProvider()          // 央行参考汇率 ×4   A 级
        ]
        if useExchangeGold {         // B 级，默认关闭
            list.append(SinaGoldProvider())
        }
        let fallback = MetricID.allCases.filter { !liveMetricIDs.contains($0) }
        list.append(MockProvider(metricIDs: fallback))
        return list
    }

    // MARK: - 刷新

    /// force = true 时跳过 TTL（面板每次打开都强刷）
    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let context = FetchContext(province: province, now: .now)
        let list = providers()

        var fetched: [Quote] = []
        var failures: [String] = []

        await withTaskGroup(of: Result<[Quote], Error>.self) { group in
            for provider in list {
                group.addTask {
                    do { return .success(try await provider.fetch(context: context)) }
                    catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let quotes): fetched.append(contentsOf: quotes)
                case .failure(let error):  failures.append(error.localizedDescription)
                }
            }
        }

        var merged = force ? [:] : quotes
        for quote in fetched {
            let spec = MetricCatalog.spec(quote.id)
            if !force,
               let existing = merged[quote.id],
               context.now.timeIntervalSince(existing.fetchedAt) < spec.ttl {
                continue                      // 未过期，保留
            }
            merged[quote.id] = quote
        }

        // 失败且无缓存 → unavailable（保留行，不隐藏）
        for provider in list {
            for id in provider.metricIDs where merged[id] == nil {
                merged[id] = .unavailable(id)
            }
        }

        merged = applyFuelBaseline(merged, force: force)
        merged = applyGoldDayOpen(merged, now: context.now)
        merged = derive(merged, now: context.now)
        // 必须放在 derive 之后：折算金价是在 derive 里才算出来的
        merged = appendLocalHistory(merged, now: context.now)
        quotes = merged
        lastRefresh = context.now
        lastFailure = failures.isEmpty ? nil : "部分数据源不可用（\(failures.count) 个）"
        saveCache()
    }

    /// 油价涨跌额来自本地基线比对
    ///
    /// 汽车之家只给当前价，不给上一期价格。「本次调价幅度」只能靠我们自己记：
    /// - 有基线且价格变了 → change = 当前 − 基线（这就是本次调价幅度）
    /// - 有基线且价格没变 → change = 0，界面显示「持平」（一个周期内不变是常态）
    /// - 没有基线（首次运行）→ change = nil，界面显示「—」，第二次调价起才有值
    private func applyFuelBaseline(_ input: [MetricID: Quote], force: Bool) -> [MetricID: Quote] {
        var out = input
        guard useLiveData else { return out }
        var store = defaults.dictionary(forKey: "fuelBaseline") as? [String: Double] ?? [:]
        var dirty = false

        for id in [MetricID.fuel92, .fuel95, .fuel98, .diesel0] {
            guard var quote = out[id], let value = quote.value else { continue }
            // 数据源已直接给出调价幅度（搜油价的「↓0.35」），无需再猜，直接采信。
            if quote.change != nil { continue }
            let key = "\(province)|\(id.rawValue)"

            if let baseline = store[key] {
                let delta = value - baseline
                quote.change = abs(delta) < 0.005 ? 0 : delta
                quote.changePct = baseline == 0 ? 0 : delta / baseline * 100
                quote.state = abs(delta) < 0.005 ? .nochange : .live
                if abs(delta) >= 0.005 {
                    store[key] = value      // 价格已生效，基线前移
                    dirty = true
                }
            } else {
                store[key] = value          // 首次：只记基线，不编造涨跌
                quote.change = nil
                quote.changePct = nil
                quote.state = .live
                dirty = true
            }
            out[id] = quote
        }

        if dirty { defaults.set(store, forKey: "fuelBaseline") }
        return out
    }

    /// 伦敦金只给当前价、不给昨收。用「当天首次观测价」作日内基准，
    /// 详情页会标「日内」，避免与「较昨收」混淆。
    private func applyGoldDayOpen(_ input: [MetricID: Quote], now: Date) -> [MetricID: Quote] {
        var out = input
        guard useLiveData, var quote = out[.london], let price = quote.value else { return out }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: now)

        var stored = defaults.dictionary(forKey: "goldDayOpen") ?? [:]
        if let day = stored["date"] as? String, day == today, let open = stored["open"] as? Double, open != 0 {
            quote.change = price - open
            quote.changePct = (price - open) / open * 100
        } else {
            stored["date"] = today
            stored["open"] = price
            defaults.set(stored, forKey: "goldDayOpen")
            quote.change = nil
            quote.changePct = nil
        }
        out[.london] = quote
        return out
    }

    /// 给「数据源不给历史」的指标做本地积累。
    ///
    /// 伦敦金的数据源（Gold API）只有当前价，没有任何历史接口。
    /// 与其编一条假曲线，不如每次刷新存一个点——用三五天自然就有走势了。
    /// 写入节流：值变化超过 0.01% 或距上次超过 1 小时才记，避免长时间挂机攒出一堆重复点。
    private func appendLocalHistory(_ input: [MetricID: Quote], now: Date) -> [MetricID: Quote] {
        var out = input
        guard useLiveData else { return out }

        var store = defaults.dictionary(forKey: "localHistory") as? [String: [[Double]]] ?? [:]
        var dirty = false

        for id in [MetricID.london, .cngoldEst] {
            guard var quote = out[id], let value = quote.value else { continue }
            if quote.series.count > 1 { continue }       // 源已给历史，不自作主张

            var points = store[id.rawValue] ?? []
            let lastT = points.last?.first
            let lastV = points.last?.last
            let stale = lastT.map { now.timeIntervalSince1970 - $0 > 3600 } ?? true
            let moved = lastV.map { abs($0 - value) / max(abs($0), 0.0001) > 0.0001 } ?? true

            if stale || moved {
                points.append([now.timeIntervalSince1970, value])
                if points.count > 240 { points.removeFirst(points.count - 240) }
                store[id.rawValue] = points
                dirty = true
            }

            let series = points.compactMap { $0.count == 2 ? $0[1] : nil }
            quote.series = series
            quote.seriesLabel = series.count > 1 ? "本地积累 \(series.count) 个采样点" : nil
            out[id] = quote
        }

        if dirty { defaults.set(store, forKey: "localHistory") }
        return out
    }

    /// 派生指标：金饰溢价 = 金店足金 − 上金所（口径见 指标体系规格 §3.3）
    private func derive(_ input: [MetricID: Quote], now: Date) -> [MetricID: Quote] {
        var out = input
        if let jewelry = input[.jewelry]?.value, let au = input[.au9999]?.value {
            out[.premium] = Quote(id: .premium,
                                  value: jewelry - au,
                                  change: nil,
                                  changePct: nil,
                                  timestamp: now,
                                  fetchedAt: now,
                                  state: .live)
        }
        // 折算金价 = XAU/USD × USD/CNY ÷ 31.1035（克/盎司）
        if let xau = input[.london]?.value, let usd = input[.usdCny]?.value, usd > 0 {
            let perGram = xau * usd / 31.1035
            let change = input[.london]?.change.map { $0 * usd / 31.1035 }
            out[.cngoldEst] = Quote(id: .cngoldEst,
                                    value: perGram,
                                    change: change,
                                    changePct: input[.london]?.changePct,
                                    timestamp: now,
                                    fetchedAt: now,
                                    state: .live,
                                    isMock: false)
        }

        return out
    }

    func quote(_ id: MetricID) -> Quote {
        quotes[id] ?? .unavailable(id)
    }

    // MARK: - 分组视图数据

    var groups: [(MetricGroup, [MetricID])] {
        MetricCatalog.grouped(visibleMetricIDs)
    }

    /// 可见指标里是否混有演示数据 —— 必须显式提示，不能让人误以为是真行情
    var hasMockData: Bool {
        visibleMetricIDs.contains { quote($0).isMock && quote($0).state != .unavailable }
    }

    var liveMetricCount: Int {
        visibleMetricIDs.filter { !quote($0).isMock }.count
    }

    // MARK: - 菜单栏标题

    /// 菜单栏文案。永远「前缀 + 数值」两段式，没有数据时是「92# —」而不是一个孤零零的破折号。
    var labelText: String {
        guard !pinnedIDs.isEmpty else { return "" }
        let id = pinnedIDs[rotationIndex % pinnedIDs.count]
        let spec = MetricCatalog.spec(id)
        let quote = self.quote(id)
        let prefix = Self.labelPrefix(id)

        if id == .fuelEvent {
            guard let value = quote.value else { return "\(prefix) —" }
            return "调价 \(Int(value))天"
        }
        guard let value = quote.value, value.isFinite, quote.state != .unavailable else {
            return "\(prefix) —"
        }
        let number = QuoteFormatter.value(value, decimals: spec.decimals)
        if id == .lpr5y { return "\(prefix) \(number)%" }
        let symbol = spec.currency?.symbol ?? ""
        return "\(prefix) \(symbol)\(number)"
    }

    private static func labelPrefix(_ id: MetricID) -> String {
        switch id {
        case .fuel92:    return "92#"
        case .fuel95:    return "95#"
        case .fuel98:    return "98#"
        case .diesel0:   return "0#"
        case .fuelEvent: return "调价"
        case .au9999:    return "金"
        case .autd:      return "延期"
        case .london:    return "伦金"
        case .cngoldEst: return "折金"
        case .jewelry:   return "足金"
        case .premium:   return "溢价"
        case .usdCny:    return "USD"
        case .eurCny:    return "EUR"
        case .jpyCny:    return "JPY"
        case .hkdCny:    return "HKD"
        case .lpr5y:     return "LPR"
        }
    }

    var labelState: QuoteState {
        guard !pinnedIDs.isEmpty else { return .unavailable }
        return quote(pinnedIDs[rotationIndex % pinnedIDs.count]).state
    }

    // MARK: - 轮播

    func startRotation() {
        stopRotation()
        guard pinnedIDs.count > 1 else { return }     // 只有一个 pin 时不起计时器
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = self?.rotationInterval ?? 4
                try? await Task.sleep(for: .seconds(interval))
                guard let self, !self.rotationPaused else { continue }
                self.rotationIndex = (self.rotationIndex + 1) % max(self.pinnedIDs.count, 1)
            }
        }
    }

    func stopRotation() {
        rotationTask?.cancel()
        rotationTask = nil
    }

    func nextPinned() {
        guard !pinnedIDs.isEmpty else { return }
        rotationIndex = (rotationIndex + 1) % pinnedIDs.count
    }
}
