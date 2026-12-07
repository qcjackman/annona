import Foundation

// MARK: - 彩种

enum LotteryGame: String, Codable, CaseIterable, Identifiable, Sendable {
    case ssq = "ssq"
    case dlt = "dlt"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ssq: return "双色球"
        case .dlt: return "大乐透"
        }
    }

    var drawSchedule: String {
        switch self {
        case .ssq: return "周二 / 四 / 日 21:30"
        case .dlt: return "周一 / 三 / 六 21:25"
        }
    }

    /// 前区/后区口径，UI 与校验共用，避免两处写死不一致
    var frontRange: ClosedRange<Int> {
        switch self {
        case .ssq: return 1...33      // 红球 6 个
        case .dlt: return 1...35      // 前区 5 个
        }
    }

    var backRange: ClosedRange<Int> {
        switch self {
        case .ssq: return 1...16      // 蓝球 1 个
        case .dlt: return 1...12      // 后区 2 个
        }
    }

    var frontCount: Int { self == .ssq ? 6 : 5 }
    var backCount: Int { self == .ssq ? 1 : 2 }

    var sourceName: String {
        switch self {
        case .ssq: return "中国福彩网"
        case .dlt: return "中国体彩网"
        }
    }
}

/// 中奖规则版本。2026-02-01 起双色球新增福运奖、大乐透奖级合并，
/// 旧期次用今天的规则回算会得到「看起来像中奖」的假结果，因此直接标为不支持。
enum LotteryRuleVersion: String, Codable, Sendable {
    case current2026
    case unsupportedLegacy

    var note: String? {
        switch self {
        case .current2026: return nil
        case .unsupportedLegacy: return "2026 年规则调整前的期次不做回算，避免误报中奖"
        }
    }
}

// MARK: - 开奖结果

struct LotteryDraw: Identifiable, Codable, Hashable, Sendable {
    let game: LotteryGame
    let issue: String
    let date: String
    var front: [Int]
    var back: [Int]
    /// 奖级 → 当期单注奖金（元）。**直接取官方接口值**，不在本地硬编码金额：
    /// 双色球一/二等奖浮动、大乐透奖池 ≥8 亿时三至七等奖上调，硬编码必然过期。
    var prizeAmounts: [String: Int] = [:]
    /// 双色球福运奖仅在执行特别规定期间有效，取该期接口的 fyjCount 判断，
    /// 不能拿当前奖池推断（奖池 <3 亿停止后，要 ≥15 亿才重新启动）。
    var fuYunActive: Bool = false
    var fetchedAt: Date = .now

    var id: String { "\(game.rawValue)-\(issue)" }

    var numbersText: String {
        let f = front.map { String(format: "%02d", $0) }.joined(separator: " ")
        let b = back.map { String(format: "%02d", $0) }.joined(separator: " ")
        return "\(f) + \(b)"
    }

    var ruleVersion: LotteryRuleVersion {
        let threshold = game == .ssq ? 2026014 : 26014
        guard let number = Int(issue), number >= threshold else { return .unsupportedLegacy }
        return .current2026
    }
}

// MARK: - 追号单

struct ChaseTicket: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let game: LotteryGame
    var front: [Int]
    var back: [Int]
    var enabled: Bool = true
    var createdAt: Date = .now

    init(id: UUID = UUID(), game: LotteryGame, front: [Int], back: [Int],
         enabled: Bool = true, createdAt: Date = .now) {
        self.id = id
        self.game = game
        self.front = front
        self.back = back
        self.enabled = enabled
        self.createdAt = createdAt
    }

    /// 单式校验：数量、范围、去重。复式/胆拖会产生多注，当前版本刻意不支持。
    var validationError: String? {
        guard front.count == game.frontCount else {
            return "\(game.displayName)需要选 \(game.frontCount) 个前区号码"
        }
        guard back.count == game.backCount else {
            return "\(game.displayName)需要选 \(game.backCount) 个后区号码"
        }
        guard Set(front).count == front.count, Set(back).count == back.count else {
            return "号码不能重复"
        }
        guard front.allSatisfy({ game.frontRange.contains($0) }) else {
            return "前区号码范围 \(game.frontRange.lowerBound)–\(game.frontRange.upperBound)"
        }
        guard back.allSatisfy({ game.backRange.contains($0) }) else {
            return "后区号码范围 \(game.backRange.lowerBound)–\(game.backRange.upperBound)"
        }
        return nil
    }

    var isValid: Bool { validationError == nil }

    var numbersText: String {
        let f = front.sorted().map { String(format: "%02d", $0) }.joined(separator: " ")
        let b = back.sorted().map { String(format: "%02d", $0) }.joined(separator: " ")
        return "\(f) + \(b)"
    }

    /// 宽松解析：用户可能用空格、逗号、顿号混着输入，也可能漏写前导零
    static func parse(_ raw: String) -> [Int] {
        let separated = raw.replacingOccurrences(of: "[,，、;；/|]", with: " ",
                                                 options: .regularExpression)
        return separated.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .compactMap { Int($0) }
    }
}

// MARK: - 中奖结果

struct LotteryHit: Codable, Hashable, Sendable {
    let level: String
    /// 当期官方公布的单注奖金（元）。nil = 未中奖或该奖级接口没给金额
    let amount: Int?
    let frontMatched: Int
    let backMatched: Int
    let note: String?

    var isWin: Bool { (amount ?? 0) > 0 }

    static let none = LotteryHit(level: "未中奖", amount: nil,
                                 frontMatched: 0, backMatched: 0, note: nil)

    static func unsupported(_ reason: String) -> LotteryHit {
        LotteryHit(level: "未核对", amount: nil, frontMatched: 0, backMatched: 0, note: reason)
    }

    var displayAmount: String {
        guard let amount else { return "—" }
        return "¥\(amount.formatted(.number.grouping(.automatic)))"
    }
}

struct ChaseResult: Identifiable, Codable, Hashable, Sendable {
    let ticketID: UUID
    let game: LotteryGame
    let issue: String
    /// 该期开奖日期（接口原始 `yyyy-MM-dd`）。旧版本记录没有这个字段，
    /// 解码为 nil 后由界面从最近开奖/历史缓存回填，避免历史记录突然空白。
    var drawDate: String? = nil
    let hit: LotteryHit
    let checkedAt: Date

    var id: String { "\(ticketID.uuidString)-\(game.rawValue)-\(issue)" }
}

// MARK: - 展示格式化（首页卡片与分页共用，避免两处写法漂移）

enum LotteryFormat {
    /// 双色球 2026138 → 6138；大乐透 26137 → 26137
    static func issue(_ raw: String) -> String {
        String(raw.suffix(raw.count > 5 ? 4 : 5))
    }

    static func date(_ raw: String) -> String {
        String(raw.suffix(5))
    }

    static func money(_ value: Int) -> String {
        guard value >= 10_000 else { return "¥\(value)" }
        return String(format: "¥%.0f万", Double(value) / 10_000)
    }
}
