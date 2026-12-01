import Foundation

// MARK: - 分组

enum MetricGroup: String, CaseIterable, Identifiable, Codable, Sendable {
    /// 收敛到只做油价后只剩这一个分组。
    /// 保留枚举而不是直接删字段，是为了后续若加入「油价占收入比」等派生指标时还有归类位。
    case energy
    var id: String { rawValue }
    var displayName: String { "油价" }
}

// MARK: - 指标 ID（一旦发布永不复用，见 边界与兜底规范 §7.3）

enum MetricID: String, CaseIterable, Identifiable, Codable, Sendable {
    case fuel92      = "fuel.92"
    case fuel95      = "fuel.95"
    case fuel98      = "fuel.98"
    case diesel0     = "fuel.0"
    /// 调价窗口（倒计时 + 上次调价结果）
    case fuelEvent   = "fuel.event"

    var id: String { rawValue }

    /// 四个油品标号（不含调价窗口）
    static let grades: [MetricID] = [.fuel92, .fuel95, .fuel98, .diesel0]

    var isGrade: Bool { Self.grades.contains(self) }
}

// MARK: - 地域

/// 指标属于哪一级。UI 按粒度决定显示什么（见 指标体系规格 §3.4）
enum ScopeKind: String, Codable, Sendable {
    case national, province, city
}

enum Scope: Codable, Hashable, Sendable {
    case national
    case province(String)
    case city(String, province: String)

    var kind: ScopeKind {
        switch self {
        case .national:            return .national
        case .province:            return .province
        case .city:                return .city
        }
    }
}

// MARK: - 涨跌基准 / 方向语义

/// 不存在"默认和昨天比"。每个指标必须声明基准。
enum ChangeBasis: String, Codable, Sendable {
    case previousSession   // 昨收盘
    case previousCycle     // 上一调价周期
    case previousMonth     // 上月值
    case previousListing   // 昨日挂牌
}

/// 汇率的方向语义是反的：USD/CNY 数值上升 = 人民币贬值
enum DirectionSemantics: String, Codable, Sendable {
    case normal
    case inverted
}

// MARK: - 状态机（六态，见 指标体系规格 §1）

enum QuoteState: String, Codable, Sendable {
    case live
    case delayed
    case closed
    case nochange
    case stale
    case unavailable
}

// MARK: - 运行时值

struct Quote: Identifiable, Codable, Hashable, Sendable {
    let id: MetricID
    var value: Double?
    var change: Double?
    var changePct: Double?
    /// 数据本身生效的时刻（如「11-26 24:00 起执行」）
    var timestamp: Date
    /// 我们拿到它的时刻
    var fetchedAt: Date
    var state: QuoteState
    var series: [Double] = []
    /// 序列的说明（如「近 7 次调价」「近 41 个交易日」）。
    /// 卖点不是数值本身，而是让用户知道这条线覆盖了多长时间——否则折线没有参照意义。
    var seriesLabel: String? = nil
    /// true 表示这条数据来自 MockProvider（演示数据），UI 必须显式标注
    var isMock: Bool = false
    /// 附带说明（如调价窗口的「下次 12-11 · 上次 ↓440 元/吨」），详情页显示
    var note: String? = nil
    /// 当数据来自备选源时，覆盖 MetricSpec 里的静态来源名——
    /// 用户有权知道看到的是哪家的数，不能让备源数据冒用主源署名。
    var sourceOverride: String? = nil

    static func unavailable(_ id: MetricID) -> Quote {
        Quote(id: id, value: nil, change: nil, changePct: nil,
              timestamp: .now, fetchedAt: .now, state: .unavailable)
    }
}

// MARK: - 币种

/// 只用于**在数字前放一个低调的符号**（¥ / $），不参与任何计算。
///
/// 汇率（USD/CNY 之类）刻意用 `nil`：它是比值不是金额，
/// 写成「¥6.66」会让人误以为这是一笔 6.66 元人民币。
enum PriceCurrency: String, Sendable {
    case cny, usd

    var symbol: String {
        switch self {
        case .cny: return "¥"
        case .usd: return "$"
        }
    }

    /// 从单位推币种，避免在 13 个 spec 里各写一遍。
    ///
    /// 规则与 `unit` 的写法绑定：`元/升` `元/克` → ¥；`USD/oz` → $；
    /// 空串（汇率比值）、`%`、`天` → nil。
    /// 新增指标时只要单位写法遵守这个约定，符号就自动正确。
    static func infer(from unit: String) -> PriceCurrency? {
        if unit.contains("美元") || unit.hasPrefix("USD") { return .usd }
        if unit.contains("元") { return .cny }
        return nil
    }
}

// MARK: - 静态元数据

struct MetricSpec: Identifiable, Sendable {
    let id: MetricID
    let group: MetricGroup
    let displayName: String
    let unit: String
    let decimals: Int
    let scopeKind: ScopeKind
    let changeBasis: ChangeBasis
    let direction: DirectionSemantics
    let ttl: TimeInterval
    let sourceName: String
    /// 数据源页面；详情页与组头据此提供「跳转到来源」
    let sourceURL: String?
    /// 货币符号（¥ / $）；非金额类指标为 nil
    let currency: PriceCurrency?
    let isDerived: Bool

    init(id: MetricID,
         group: MetricGroup,
         displayName: String,
         unit: String,
         decimals: Int,
         scopeKind: ScopeKind,
         changeBasis: ChangeBasis,
         direction: DirectionSemantics = .normal,
         ttl: TimeInterval,
         sourceName: String,
         sourceURL: String? = nil,
         currency: PriceCurrency? = nil,
         isDerived: Bool = false) {
        self.id = id
        self.group = group
        self.displayName = displayName
        self.unit = unit
        self.decimals = decimals
        self.scopeKind = scopeKind
        self.changeBasis = changeBasis
        self.direction = direction
        self.ttl = ttl
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        // 显式传入优先，否则按单位推断（见 PriceCurrency.infer）
        self.currency = currency ?? PriceCurrency.infer(from: unit)
        self.isDerived = isDerived
    }
}

// MARK: - 格式化（所有数字规则集中在这里，见 边界与兜底规范 §3.4）

enum QuoteFormatter {

    static func value(_ value: Double?, decimals: Int) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.\(decimals)f", value)
    }

    /// 涨跌文案。用 U+2212 负号，不用连字符。
    static func delta(_ quote: Quote, spec: MetricSpec) -> String {
        guard let change = quote.change, change.isFinite else { return "—" }
        if quote.state == .nochange || abs(change) < 0.000_001 { return "持平" }
        let arrow = change > 0 ? "↑" : "↓"
        return arrow + String(format: "%.\(spec.decimals)f", abs(change))
    }

    static func relativeTime(_ date: Date, now: Date = .now) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86_400)) 天前"
    }

    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }

    /// 数据时间的呈现。
    ///
    /// 油价的 `timestamp` 是**日期粒度**（页面只给「数据更新于 2026-11-27」），
    /// 拿它算「几小时前」会得出「12 小时前」这种误导性结论。
    /// 日粒度就老实说「数据 11-27」，让用户能看出源有没有更新。
    /// 「11-27」
    static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }

    /// 数据时间只到「日」（00:00:00），如油价的「数据更新于 11-27」
    static func isDateGranular(_ quote: Quote) -> Bool {
        let parts = Calendar.current.dateComponents(in: TimeZone(identifier: "Asia/Shanghai")!,
                                                    from: quote.timestamp)
        return (parts.hour ?? 1) == 0 && (parts.minute ?? 0) == 0
    }

    static func dataTimeLabel(_ quote: Quote) -> String {
        if isDateGranular(quote) {
            let f = DateFormatter()
            f.dateFormat = "MM-dd"
            f.timeZone = TimeZone(identifier: "Asia/Shanghai")
            return "数据 " + f.string(from: quote.timestamp)
        }
        return relativeTime(quote.timestamp)
    }
}
