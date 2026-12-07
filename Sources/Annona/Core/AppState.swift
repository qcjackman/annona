import Foundation
import SwiftUI

/// 菜单栏展示形态。Logo 模式只放一个单色图标，适合不想在菜单栏上堆数字的场景。
enum MenuBarDisplayMode: String {
    case metrics = "metrics"
    case logo = "logo"
}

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

    /// 是否正在看彩票追号分页（同样在面板内切换）
    @Published var showingLottery = false
    private let nationTTL: TimeInterval = 3 * 3600

    // MARK: 配置（W1 直接落在 UserDefaults，W2 迁到配置文件）
    @Published var province: String = "上海" {
        didSet { defaults.set(province, forKey: "province") }
    }
    // MARK: 我的车（用于成本测算）

    /// 油箱容量（升）。默认 50——国内紧凑型车最常见的规格
    @Published var tankCapacity: Double = {
        let saved = AppDefaults.shared.double(forKey: "tankCapacity")
        return saved > 0 ? saved : 50
    }() {
        didSet { defaults.set(tankCapacity, forKey: "tankCapacity") }
    }

    /// 百公里油耗（升）。默认 7.5——1.5T 紧凑型车的典型值
    @Published var fuelConsumption: Double = {
        let saved = AppDefaults.shared.double(forKey: "fuelConsumption")
        return saved > 0 ? saved : 7.5
    }() {
        didSet { defaults.set(fuelConsumption, forKey: "fuelConsumption") }
    }

    /// 面板显示的指标。持久化，避免用户每次重开都要重选。
    @Published var visibleMetricIDs: [MetricID] = MetricCatalog.defaultVisible {
        didSet {
            reconcileVisibility()
            saveConfig()
        }
    }
    /// 菜单栏轮播项。收敛后默认只 pin 92#——大多数人加的就是 92#，
    /// 让它常驻比轮播四个标号更有用。可在设置页增减，最多 3 项。
    @Published var pinnedIDs: [MetricID] = [.fuel92] {
        didSet {
            // 至少留一个 pin（否则菜单栏空白），最多 3 个（导航栏宽度有限）。
            if pinnedIDs.isEmpty { pinnedIDs = [.fuel92] }
            if pinnedIDs.count > 3 { pinnedIDs = Array(pinnedIDs.prefix(3)) }
            rotationIndex = rotationIndex % max(pinnedIDs.count, 1)
            saveConfig()
            // 配置变了要立刻生效：startRotation 自身会先 cancel 旧任务，可安全重入。
            startRotation()
        }
    }
    /// 菜单栏是显示指标还是只显示 Logo。切换后立即生效并持久化。
    @Published var menuBarDisplayMode: MenuBarDisplayMode = .metrics {
        didSet {
            saveConfig()
            // Logo 模式下没有数字需要轮播，startRotation 会顺手停掉计时器。
            startRotation()
        }
    }

    // MARK: 导航
    @Published var selectedMetric: MetricID?

    // MARK: 轮播
    @Published private(set) var rotationIndex: Int = 0
    @Published var rotationPaused: Bool = false
    @Published var rotationInterval: TimeInterval = 4 {
        didSet {
            saveConfig()
            startRotation()   // 改间隔后立刻按新间隔轮播
        }
    }

    private var rotationTask: Task<Void, Never>?
    /// 显式绑定 bundle id 对应的域。
    ///
    /// `UserDefaults.standard` 在 .app 里运行时等价于本 App 的域，
    /// 但直接用 `--dump-label` / `--probe` 跑裸二进制时，域会变成别的，
    /// 读不到用户设置（曾导致命令行验证一直用的是默认省「上海」，与界面不符）。
    private let defaults = AppDefaults.shared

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
        loadConfig()
        loadCache()
    }

    // MARK: - 配置持久化（visibleMetricIDs / pinnedIDs / 轮播间隔 / 菜单栏模式）

    private let visibleKey = "visibleMetricIDs"
    private let pinnedKey = "pinnedIDs"
    private let rotationKey = "rotationInterval"
    private let displayModeKey = "menuBarDisplayMode"

    /// 恢复配置期间禁止回写。
    ///
    /// `@Published` 的 didSet 在 init 里赋值时同样会触发；如果一边读磁盘一边写回，
    /// 先加载的 visibleMetricIDs 会用「尚未加载」的 pinnedIDs / 轮播间隔 /
    /// 菜单栏模式覆盖磁盘，后面的键就再也读不到用户上次的选择——
    /// 表现为选了 Logo 重启又变回指标轮播，轮播项与间隔也会一起丢。
    private var isRestoringConfig = false

    /// 从磁盘恢复配置。健壮性：过滤未知 ID（可能来自降级版本写的旧配置），
    /// 空数组视为用户主动清空，予以保留；键不存在时用默认值。
    private func loadConfig() {
        isRestoringConfig = true
        defer {
            // pinnedIDs 在 visibleMetricIDs 之后加载，这里补一次一致性校正
            reconcileVisibility()
            isRestoringConfig = false
            // 所有键都读完再统一落盘：未知模式也在这里被规范化为默认值
            saveConfig()
            startRotation()
        }

        if let raw = defaults.array(forKey: visibleKey) as? [String] {
            let ids = raw.compactMap { MetricID(rawValue: $0) }
            visibleMetricIDs = ids
        }
        if let raw = defaults.array(forKey: pinnedKey) as? [String] {
            let ids = raw.compactMap { MetricID(rawValue: $0) }
            // 至少保留一个 pin，否则菜单栏是空的
            pinnedIDs = ids.isEmpty ? [.fuel92] : Array(ids.prefix(3))
        }
        if let interval = defaults.object(forKey: rotationKey) as? Double, interval > 0 {
            rotationInterval = interval
        }
        // 未知值（来自降级/升级版本）按默认指标模式处理，不让菜单栏突然变空白。
        if let rawMode = defaults.string(forKey: displayModeKey),
           let mode = MenuBarDisplayMode(rawValue: rawMode) {
            menuBarDisplayMode = mode
        } else {
            menuBarDisplayMode = .metrics
        }
    }

    /// 写回配置。由相关 @Published 属性的 didSet 触发；加载配置期间跳过。
    private func saveConfig() {
        guard !isRestoringConfig else { return }
        defaults.set(visibleMetricIDs.map(\.rawValue), forKey: visibleKey)
        defaults.set(pinnedIDs.map(\.rawValue), forKey: pinnedKey)
        defaults.set(rotationInterval, forKey: rotationKey)
        defaults.set(menuBarDisplayMode.rawValue, forKey: displayModeKey)
    }

    /// 让「菜单栏轮播」和「全国对比」跟随可见性。
    ///
    /// 隐藏的标号如果还留在 pinnedIDs 里，菜单栏仍会显示它——「关掉 98#」就只关了首页。
    /// 初始化时 pinnedIDs 比 visibleMetricIDs 后加载，所以 loadConfig 末尾也要再校一次。
    private func reconcileVisibility() {
        let visible = Set(visibleMetricIDs)
        guard !visible.isEmpty else { return }

        let kept = pinnedIDs.filter { visible.contains($0) }
        if kept != pinnedIDs {
            pinnedIDs = kept.isEmpty ? [visibleMetricIDs[0]] : kept
        }
        if !visible.contains(nationMetric),
           let firstGrade = MetricID.grades.first(where: { visible.contains($0) }) {
            nationMetric = firstGrade
        }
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

        // 缓存取出后必须按 TTL 重算状态。
        // 直接沿用缓存里的 .live 会让断网用户看到「过期数据却标记为正常」——
        // 规范 §1 要求超过 TTL 且刷新未成功时应降级为 .stale（secondary 色 + 数据日期）。
        let now = Date()
        var restored: [MetricID: Quote] = [:]
        for var quote in list {
            let spec = MetricCatalog.spec(quote.id)
            if quote.state != .unavailable,
               now.timeIntervalSince(quote.fetchedAt) > spec.ttl {
                quote.state = .stale
            }
            restored[quote.id] = quote
        }
        quotes = restored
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

    /// 主源在前，备源在后（refresh 里按此优先级合并：主源有效值优先，备源只补缺）。
    /// 调价日历不走 provider 机制——它要同时产出 Quote 和历史列表，
    /// 单独在 refresh 里处理（见 refreshFuelCalendar）。
    /// 带来源身份的 provider：isBackup 明确标记是不是备源，
    /// 不依赖数组下标——诊断模式只有备源时下标是 0，但身份仍是备源。
    private struct ProviderEntry {
        let provider: QuoteProvider
        let isBackup: Bool
    }

    private func providers() -> [ProviderEntry] {
        guard useLiveData else {
            return [ProviderEntry(provider: MockProvider(metricIDs: MetricID.allCases), isBackup: false)]
        }
        // 诊断开关：ANNONA_FALLBACK_ONLY=1 时只走备源，用于验证主源故障时的补位能力。
        // 正常分发不需要设置，与 build-app.sh 的 ANNONA_SWIFT_FLAGS 风格一致。
        if ProcessInfo.processInfo.environment["ANNONA_FALLBACK_ONLY"] == "1" {
            return [ProviderEntry(provider: AbapiOilProvider(), isBackup: true)]
        }
        return [
            ProviderEntry(provider: SoyoujiaOilProvider(), isBackup: false),
            ProviderEntry(provider: AbapiOilProvider(), isBackup: true)
        ]
    }

    // MARK: - 刷新

    /// force = true 时跳过 TTL（面板每次打开都强刷）
    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let context = FetchContext(province: province, now: .now)
        let list = providers()

        // 每条结果带上明确的「是否备源」身份（不依赖下标，诊断模式只有备源时也能正确标记）。
        // 合并时主源在前、备源在后，保证主源有效值永远优先。
        struct FetchOutcome: Sendable {
            let isBackup: Bool
            let result: Result<[Quote], Error>
        }
        var outcomes: [FetchOutcome] = []
        await withTaskGroup(of: FetchOutcome.self) { group in
            for entry in list {
                group.addTask {
                    let result: Result<[Quote], Error>
                    do { result = .success(try await entry.provider.fetch(context: context)) }
                    catch { result = .failure(error) }
                    return FetchOutcome(isBackup: entry.isBackup, result: result)
                }
            }
            for await outcome in group { outcomes.append(outcome) }
        }
        // 主源先处理，备源后处理（只在主源没给到时才补位）
        outcomes.sort { !$0.isBackup && $1.isBackup }

        var failures: [String] = []
        var fallbackIDs: Set<MetricID> = []
        var primaryFailed = false
        /// 主源本轮实际给出的有效标号。备源只补这个集合之外的，绝不覆盖主源结果。
        var primaryProvidedIDs: Set<MetricID> = []

        // 单源守卫 + 双源优先级：以现有数据为基线，只让「取到且有效」的新结果覆盖。
        // ① 即使 force 刷新也不清空基线——网络抖动不该抹掉上一轮的好数据；
        // ② 解析异常吐出的 value=nil 占位 Quote 绝不覆盖缓存里的有效值；
        // ③ 备源只补主源没给到的标号，不覆盖主源的有效值。
        var merged = quotes
        var freshIDs: Set<MetricID> = []
        for outcome in outcomes {
            switch outcome.result {
            case .failure(let error):
                failures.append(error.localizedDescription)
                if !outcome.isBackup { primaryFailed = true }
            case .success(let batch):
                for quote in batch where quote.value != nil && quote.state != .unavailable {
                    if !outcome.isBackup {
                        primaryProvidedIDs.insert(quote.id)   // 主源给了，记下来
                    } else if primaryProvidedIDs.contains(quote.id) {
                        continue                              // 备源不覆盖主源有效值
                    }
                    let spec = MetricCatalog.spec(quote.id)
                    if !force,
                       let existing = merged[quote.id],
                       existing.state != .unavailable,
                       context.now.timeIntervalSince(existing.fetchedAt) < spec.ttl {
                        continue                      // 未过期，保留
                    }
                    if outcome.isBackup {
                        // 备源无涨跌字段、无静态历史，且「更新时间」不是数据生效日——
                        // 这些口径差异在状态里明示，稍后 timestamp 由调价日历修正。
                        fallbackIDs.insert(quote.id)
                    }
                    merged[quote.id] = quote
                    freshIDs.insert(quote.id)
                }
            }
        }

        // 失败且无缓存 → unavailable（保留行，不隐藏）
        for entry in list {
            for id in entry.provider.metricIDs where merged[id] == nil {
                merged[id] = .unavailable(id)
            }
        }

        // 有缓存但本轮没取到有效新值 → 标 stale
        for id in MetricID.allCases where !freshIDs.contains(id) {
            guard var q = merged[id], q.value != nil, q.state != .unavailable else { continue }
            q.state = .stale
            merged[id] = q
        }

        quotes = merged
        lastRefresh = context.now
        await refreshNationRank()
        await refreshFuelCalendar()

        // 备源的「更新时间」是每日刷新时刻（如 12-01），不是价格生效日（调价日 11-27）。
        // 用调价日历里最近已公布日修正，避免「抓取时间冒充数据时间」。
        if !fallbackIDs.isEmpty {
            let effective = fuelHistory.first.map { entry in
                Calendar(identifier: .gregorian).startOfDay(for: entry.date)
            }
            for id in fallbackIDs {
                guard var q = quotes[id] else { continue }
                if let effective { q.timestamp = effective }
                quotes[id] = q
            }
        }
        // 保存缓存（修正过 timestamp 后的结果）
        saveCache()

        // 状态提示：主源挂了但备源补上，用户应当知情（数据来自备用源）
        if primaryFailed && !fallbackIDs.isEmpty {
            lastFailure = "主源不可用，已切换备用源（\(fallbackIDs.count) 项）"
        } else if !failures.isEmpty {
            lastFailure = "部分数据源不可用（\(failures.count) 个）"
        } else {
            lastFailure = nil
        }
    }

    // 注：原 applyFuelBaseline 已删除。主源搜油价直接给出带符号的调价幅度
    // （见 OilProvider.parseCards 的 change 字段，持平时为 0），不再需要本地基线推算。
    // 保留旧逻辑只会在 `if quote.change != nil { continue }` 上空转，属死代码。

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
            // 双源：主源失败或结果不完整时，用 ttyjw（历史/幅度）+ 小熊（下次日期）补全
            let entries = try await FuelCalendar.fetchEntriesWithFallback()
            quotes[.fuelEvent] = FuelCalendar.makeQuote(entries, now: .now)
            fuelHistory = FuelCalendar.history(entries, now: .now)
            // 调价日提醒（用户开启时才会真正发通知，内部有授权与去重判断）
            await NotificationManager.shared.checkAndNotify(entries: entries)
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
        guard !isRestoringConfig else { return }
        // Logo 模式没数字可轮播；单 pin 也不启动计时器。
        guard menuBarDisplayMode == .metrics, pinnedIDs.count > 1 else { return }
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
