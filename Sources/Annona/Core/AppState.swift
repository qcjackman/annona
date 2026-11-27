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

    /// 已发生的调价记录（新 → 旧），供详情页展示
    @Published private(set) var fuelHistory: [FuelCalendar.Entry] = []

    /// 本省 92# 在全国 31 省中的位置。nil = 还没拿到全国表
    @Published private(set) var nationRank: NationRank?
    private var lastNationFetch: Date?
    private var nationTable: [SoyoujiaOilProvider.ProvincePrices] = []

    /// 榜单看哪个标号（92 / 95 / 98 / 0#）
    @Published var nationMetric: MetricID = .fuel92 {
        didSet {
            guard nationMetric != oldValue, !nationTable.isEmpty else { return }
            nationRank = NationRank.compute(nationTable, province: province, metric: nationMetric)
        }
    }

    /// 是否正在看全国排行榜
    @Published var showingNationRank = false

    /// 是否正在看设置页（和详情页一样，在面板内切换，不另开窗口）
    @Published var showingSettings = false
    private let nationTTL: TimeInterval = 3 * 3600

    // MARK: 配置（W1 直接落在 UserDefaults，W2 迁到配置文件）
    @Published var province: String = "上海" {
        didSet { defaults.set(province, forKey: "province") }
    }
    // MARK: 我的车（用于成本测算）

    /// 油箱容量（升）。默认 50——国内紧凑型车最常见的规格
    @Published var tankCapacity: Double = {
        let saved = UserDefaults(suiteName: "com.shaun.annona")?.double(forKey: "tankCapacity") ?? 0
        return saved > 0 ? saved : 50
    }() {
        didSet { defaults.set(tankCapacity, forKey: "tankCapacity") }
    }

    /// 百公里油耗（升）。默认 7.5——1.5T 紧凑型车的典型值
    @Published var fuelConsumption: Double = {
        let saved = UserDefaults(suiteName: "com.shaun.annona")?.double(forKey: "fuelConsumption") ?? 0
        return saved > 0 ? saved : 7.5
    }() {
        didSet { defaults.set(fuelConsumption, forKey: "fuelConsumption") }
    }

    @Published var visibleMetricIDs: [MetricID] = MetricCatalog.defaultVisible
        /// 菜单栏轮播项。收敛后只有油价可看，默认只 pin 92#——
    /// 大多数人加的就是 92#，让它常驻比轮播四个标号更有用
    @Published var pinnedIDs: [MetricID] = [.fuel92]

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

    /// 已接入真实数据源的指标（收敛后就是全部）
    private let liveMetricIDs: Set<MetricID> = [.fuel92, .fuel95, .fuel98, .diesel0, .fuelEvent]

    init() {
        // 只接受 31 个省级行政区里的名字：旧版本可能存过不规范的值，
        // 直接拿去做 slug 会拼出一个 404 的 URL，表现为油价永远加载失败
        if let saved = defaults.string(forKey: "province"), Province.isValid(saved) {
            province = saved
        } else {
            // 默认值也要落盘：否则磁盘上根本没有 province 键，
            // 内存是「上海」、缓存却是别的省的价格，两者对不上。
            defaults.set(province, forKey: "province")
        }
        loadCache()
    }

    // MARK: - 本地缓存（stale-while-revalidate）

    /// 上次成功刷新的结果落盘，启动时先渲染再联网。
    ///
    /// 没有它的话，冷启动到首个真实数据到位之间有 4–6 秒空窗（油价页有 565 KB），
    /// 菜单栏会先显示 `92# —`，看起来像坏了。用户已经为此提过一次。
    private let cacheKey = "quoteCache"
    private let cacheProvinceKey = "quoteCacheProvince"

    private func loadCache() {
        // 缓存必须与当前省份匹配。
        // 否则会出现「省份显示上海、价格是北京」——省份被重置或首次运行时尤其容易踩到。
        guard defaults.string(forKey: cacheProvinceKey) == province else { return }
        guard let data = defaults.data(forKey: cacheKey),
              let list = try? JSONDecoder().decode([Quote].self, from: data),
              !list.isEmpty else { return }
        quotes = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        lastRefresh = list.map(\.fetchedAt).max()
    }

    /// 只缓存**成功**的结果。
    ///
    /// 曾经把 `unavailable` 也写进去，导致一次网络抖动就被固化：
    /// 下次启动读到「未过期」的失败结果，整个 TTL（3 小时）内都不会重试，
    /// 界面一直是「—」，而 footer 还显示正常——最难排查的那种状态。
    private func saveCache() {
        let list = quotes.values.filter { $0.state != .unavailable }
        guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else { return }
        defaults.set(data, forKey: cacheKey)
        defaults.set(province, forKey: cacheProvinceKey)
    }

    // MARK: - Provider 装配

    private func providers() -> [QuoteProvider] {
        guard useLiveData else {
            return [MockProvider(metricIDs: MetricID.allCases)]
        }
        // 调价日历不走 provider 机制——它要同时产出 Quote 和历史列表，
        // 单独在 refresh 里处理（见 refreshFuelCalendar）
        return [SoyoujiaOilProvider()]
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
               existing.state != .unavailable,      // 失败结果不算缓存，必须重试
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

        quotes = merged
        lastRefresh = context.now
        lastFailure = failures.isEmpty ? nil : "部分数据源不可用（\(failures.count) 个）"
        await refreshNationRank()
        await refreshFuelCalendar()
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

    func quote(_ id: MetricID) -> Quote {
        quotes[id] ?? .unavailable(id)
    }

    /// 全国 31 省表的缓存与重算。
    ///
    /// 表本身 3 小时有效（省级价格一天最多变两次）；但**切换省份时必须立刻重算**，
    /// 否则用户切到山东后，排名还显示北京的。
    private func refreshNationRank() async {
        guard useLiveData else { return }
        let expired = lastNationFetch.map { Date().timeIntervalSince($0) > nationTTL } ?? true

        if nationTable.isEmpty || expired,
           let table = try? await SoyoujiaOilProvider.fetchNationTable(),
           !table.isEmpty {
            nationTable = table
            lastNationFetch = .now
        }
        if !nationTable.isEmpty {
            nationRank = NationRank.compute(nationTable, province: province, metric: nationMetric)
        }
    }

    /// 调价日历：既算「还有几天」，也把历史调价记录留下来给详情页。
    ///
    /// 不走 QuoteProvider 是因为一个源要产出两种东西（单条指标 + 一张历史表），
    /// 塞进 provider 的返回类型反而绕。
    private func refreshFuelCalendar() async {
        guard useLiveData else { return }
        do {
            let entries = try await FuelCalendar.fetchEntries()
            quotes[.fuelEvent] = FuelCalendar.makeQuote(entries, now: .now)
            fuelHistory = FuelCalendar.history(entries, now: .now)
        } catch {
            if quotes[.fuelEvent] == nil {
                quotes[.fuelEvent] = .unavailable(.fuelEvent)
            }
            lastFailure = "调价日历不可用"
        }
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
