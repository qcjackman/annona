import Foundation

/// 中奖判定。**只判命中与奖级，金额一律取开奖接口当期值**：
/// - 双色球一/二等奖是浮动奖，每期不同；
/// - 双色球福运奖由奖池触发/停止，有滞回；
/// - 大乐透奖池 ≥8 亿时三至七等奖上调 20%–40%（2026-02 新规）。
/// 本地硬编码金额必然在某个奖池状态下算错。
enum LotteryRules {

    static func hit(ticket: ChaseTicket, draw: LotteryDraw) -> LotteryHit {
        guard ticket.game == draw.game else {
            return .unsupported("彩种不一致，没法核对")
        }
        guard draw.ruleVersion == .current2026 else {
            return .unsupported(draw.ruleVersion.note ?? "规则版本不支持")
        }
        guard ticket.isValid else {
            return .unsupported("号码格式不对，没法核对")
        }

        let f = Set(ticket.front).intersection(Set(draw.front)).count
        let b = Set(ticket.back).intersection(Set(draw.back)).count

        switch draw.game {
        case .ssq: return ssqHit(front: f, back: b, draw: draw)
        case .dlt: return dltHit(front: f, back: b, draw: draw)
        }
    }

    // MARK: 双色球（2026-02-01 起，含福运奖）

    /// 6+1 一等 / 6+0 二等 / 5+1 三等 / 5+0·4+1 四等 /
    /// 4+0·3+1 五等 / 2+1·1+1·0+1 六等 / 3+0 福运奖（执行特别规定期间）
    private static func ssqHit(front f: Int, back b: Int, draw: LotteryDraw) -> LotteryHit {
        let level: String?
        switch (f, b) {
        case (6, 1): level = "一等奖"
        case (6, 0): level = "二等奖"
        case (5, 1): level = "三等奖"
        case (5, 0), (4, 1): level = "四等奖"
        case (4, 0), (3, 1): level = "五等奖"
        case (2, 1), (1, 1), (0, 1): level = "六等奖"
        case (3, 0) where draw.fuYunActive: level = "福运奖"
        default: level = nil
        }
        guard let level else { return LotteryHit(level: "未中奖", amount: nil,
                                                 frontMatched: f, backMatched: b, note: nil) }
        return makeHit(level: level, front: f, back: b, draw: draw)
    }

    // MARK: 大乐透（2026-02-02 起，7 个奖级 / 13 个中奖条件）

    private static func dltHit(front f: Int, back b: Int, draw: LotteryDraw) -> LotteryHit {
        let level: String?
        switch (f, b) {
        case (5, 2): level = "一等奖"
        case (5, 1): level = "二等奖"
        case (5, 0), (4, 2): level = "三等奖"
        case (4, 1): level = "四等奖"
        case (4, 0), (3, 2): level = "五等奖"
        case (3, 1), (2, 2): level = "六等奖"
        case (3, 0), (2, 1), (1, 2), (0, 2): level = "七等奖"
        default: level = nil
        }
        guard let level else { return LotteryHit(level: "未中奖", amount: nil,
                                                 frontMatched: f, backMatched: b, note: nil) }
        return makeHit(level: level, front: f, back: b, draw: draw)
    }

    private static func makeHit(level: String, front: Int, back: Int,
                                draw: LotteryDraw) -> LotteryHit {
        let amount = draw.prizeAmounts[level] ?? (level == "福运奖" ? 5 : nil)
        let note = amount == nil ? "该奖级本期接口未给出金额" : nil
        return LotteryHit(level: level, amount: amount, frontMatched: front,
                          backMatched: back, note: note)
    }
}
