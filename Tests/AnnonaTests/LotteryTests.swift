import XCTest
@testable import Annona

/// 彩票模块的解析与中奖判定契约。
/// 官方接口会改字段、规则在 2026-02 变过两次，这类测试是唯一能防止「静默算错奖」的护栏。
final class LotteryTests: XCTestCase {

    private func fixture(_ name: String) -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try! Data(contentsOf: url)
    }

    private func json(_ raw: String) -> Data { Data(raw.utf8) }

    private func ssqDraw(front: [Int] = [1, 2, 3, 4, 5, 6],
                         back: Int = 7,
                         fuYun: Bool = false,
                         issue: String = "2026138") -> LotteryDraw {
        var amounts = ["一等奖": 10_000_000, "二等奖": 300_000, "三等奖": 3000,
                       "四等奖": 200, "五等奖": 10, "六等奖": 5]
        if fuYun { amounts["福运奖"] = 5 }
        return LotteryDraw(game: .ssq, issue: issue, date: "2026-12-01",
                           front: front, back: [back], prizeAmounts: amounts,
                           fuYunActive: fuYun)
    }

    private func dltDraw(front: [Int] = [1, 2, 3, 4, 5],
                         back: [Int] = [6, 7],
                         issue: String = "26137") -> LotteryDraw {
        let amounts = ["一等奖": 9_622_283, "二等奖": 71_190, "三等奖": 6666,
                       "四等奖": 380, "五等奖": 200, "六等奖": 18, "七等奖": 7]
        return LotteryDraw(game: .dlt, issue: issue, date: "2026-11-30",
                           front: front, back: back, prizeAmounts: amounts)
    }

    private func ticket(_ game: LotteryGame, front: [Int], back: [Int]) -> ChaseTicket {
        ChaseTicket(game: game, front: front, back: back)
    }

    func testLotteryFormatSharedByHomeAndPage() {
        XCTAssertEqual(LotteryFormat.issue("2026138"), "6138")
        XCTAssertEqual(LotteryFormat.issue("26137"), "26137")
        XCTAssertEqual(LotteryFormat.date("2026-12-01"), "12-01")
        XCTAssertEqual(LotteryFormat.money(10000000), "¥1000万")
        XCTAssertEqual(LotteryFormat.money(3000), "¥3000")
    }

    // MARK: - 双色球解析

    func testSSQParseOfficialFixture() throws {
        let draws = try SSQProvider.parse(fixture("ssq"))
        XCTAssertEqual(draws.count, 3)
        let latest = draws[0]
        XCTAssertEqual(latest.issue, "2026138")
        XCTAssertEqual(latest.date, "2026-12-01")
        XCTAssertEqual(latest.front, [2, 14, 19, 21, 24, 27])
        XCTAssertEqual(latest.back, [10])
        XCTAssertEqual(latest.prizeAmounts["一等奖"], 10_000_000, "浮动奖金额必须取接口值，不能硬编码")
        XCTAssertEqual(latest.prizeAmounts["六等奖"], 5)
        XCTAssertFalse(latest.fuYunActive)
        XCTAssertEqual(latest.ruleVersion, .current2026)
        XCTAssertNil(latest.prizeAmounts["福运奖"], "该期未派发福运奖，不能凭空补一个")
    }

    func testSSQParseFuYunFields() throws {
        let raw = """
        {"state":0,"message":"查询成功","result":[{"name":"双色球","code":"2026070",
        "date":"2026-07-05(日)","red":"01,04,07,21,29,30","blue":"01",
        "fyjCount":"10565919","fyjMoney":"5","prizegrades":[]}]}
        """
        let draws = try SSQProvider.parse(json(raw))
        XCTAssertTrue(draws[0].fuYunActive)
        XCTAssertEqual(draws[0].prizeAmounts["福运奖"], 5)
    }

    func testSSQParseRejectsBadBallCount() {
        let raw = """
        {"state":0,"result":[{"code":"2026138","date":"2026-12-01(二)",
        "red":"01,02,03,04,05","blue":"10","prizegrades":[]}]}
        """
        XCTAssertThrowsError(try SSQProvider.parse(json(raw)))
    }

    func testSSQParseSurfacesAPIFailure() {
        let raw = #"{"state":1,"message":"查询过于频繁","result":[]}"#
        XCTAssertThrowsError(try SSQProvider.parse(json(raw))) { error in
            guard case LotteryFetchError.api = error else {
                return XCTFail("应为接口业务失败，实际：\(error)")
            }
        }
    }

    // MARK: - 大乐透解析

    func testDLTParseOfficialFixture() throws {
        let draws = try DLTProvider.parse(fixture("dlt"))
        XCTAssertEqual(draws.count, 3)
        let latest = draws[0]
        XCTAssertEqual(latest.issue, "26137")
        XCTAssertEqual(latest.front, [1, 6, 10, 17, 26])
        XCTAssertEqual(latest.back, [2, 5])
        XCTAssertEqual(latest.prizeAmounts["三等奖"], 6666, "奖池 ≥8 亿时三等奖上调到 6666")
        XCTAssertEqual(latest.prizeAmounts["一等奖"], 9_622_283)
        XCTAssertNil(latest.prizeAmounts["一等奖(追加)"], "追加口径不能混进基本投注")
        let older = draws[1]
        XCTAssertEqual(older.prizeAmounts["三等奖"], 5000, "上一期奖池未达 8 亿，仍是 5000")
    }

    func testDLTParseSkipsUnopenedIssue() throws {
        let raw = """
        {"success":true,"errorCode":"0","value":{"list":[
          {"lotteryDrawNum":"26999","lotteryDrawTime":"2026-12-05",
           "lotteryDrawResult":"01 02 03 04 05 06 07","lotteryDrawStatus":10,
           "prizeLevelList":[]}
        ]}}
        """
        XCTAssertTrue(try DLTProvider.parse(json(raw)).isEmpty, "未开奖期次不能进入结果列表")
    }

    func testDLTParseRejectsOutOfRangeBack() {
        let raw = """
        {"success":true,"errorCode":"0","value":{"list":[
          {"lotteryDrawNum":"26137","lotteryDrawTime":"2026-11-30",
           "lotteryDrawResult":"01 02 03 04 05 06 13","lotteryDrawStatus":20,
           "prizeLevelList":[]}
        ]}}
        """
        XCTAssertThrowsError(try DLTProvider.parse(json(raw)))
    }

    // MARK: - 追号单校验

    func testTicketValidation() {
        XCTAssertNil(ticket(.ssq, front: [1, 2, 3, 4, 5, 6], back: [16]).validationError)
        XCTAssertNotNil(ticket(.ssq, front: [1, 2, 3, 4, 5], back: [7]).validationError)
        XCTAssertNotNil(ticket(.ssq, front: [1, 2, 3, 4, 5, 5], back: [7]).validationError)
        XCTAssertNotNil(ticket(.ssq, front: [1, 2, 3, 4, 5, 34], back: [7]).validationError)
        XCTAssertNotNil(ticket(.dlt, front: [1, 2, 3, 4, 5], back: [1, 13]).validationError)
        XCTAssertNil(ticket(.dlt, front: [1, 2, 3, 4, 5], back: [1, 12]).validationError)
    }

    func testTicketParsesLooseInput() {
        XCTAssertEqual(ChaseTicket.parse("01, 2、3 04;5"), [1, 2, 3, 4, 5])
    }

    // MARK: - 双色球中奖表

    func testSSQHitTable() {
        let draw = ssqDraw()
        let cases: [([Int], Int, String)] = [
            ([1, 2, 3, 4, 5, 6], 7, "一等奖"),
            ([1, 2, 3, 4, 5, 6], 8, "二等奖"),
            ([1, 2, 3, 4, 5, 9], 7, "三等奖"),
            ([1, 2, 3, 4, 5, 9], 8, "四等奖"),
            ([1, 2, 3, 4, 8, 9], 7, "四等奖"),
            ([1, 2, 3, 4, 8, 9], 8, "五等奖"),
            ([1, 2, 3, 8, 9, 10], 7, "五等奖"),
            ([1, 2, 8, 9, 10, 11], 7, "六等奖"),
            ([1, 8, 9, 10, 11, 12], 7, "六等奖"),
            ([8, 9, 10, 11, 12, 13], 7, "六等奖"),
            ([8, 9, 10, 11, 12, 13], 8, "未中奖")
        ]
        for (front, back, expected) in cases {
            let hit = LotteryRules.hit(ticket: ticket(.ssq, front: front, back: [back]), draw: draw)
            XCTAssertEqual(hit.level, expected, "front=\(front) back=\(back)")
        }
    }

    func testSSQFuYunOnlyWhenActive() {
        let front = [1, 2, 3, 8, 9, 10]
        let active = LotteryRules.hit(ticket: ticket(.ssq, front: front, back: [8]),
                                      draw: ssqDraw(fuYun: true))
        XCTAssertEqual(active.level, "福运奖")
        XCTAssertEqual(active.amount, 5)
        let inactive = LotteryRules.hit(ticket: ticket(.ssq, front: front, back: [8]),
                                        draw: ssqDraw(fuYun: false))
        XCTAssertEqual(inactive.level, "未中奖", "奖池 <3 亿停止后 3+0 不中奖")
    }

    // MARK: - 大乐透中奖表

    func testDLTHitTable() {
        let draw = dltDraw()
        let cases: [([Int], [Int], String)] = [
            ([1, 2, 3, 4, 5], [6, 7], "一等奖"),
            ([1, 2, 3, 4, 5], [6, 8], "二等奖"),
            ([1, 2, 3, 4, 5], [8, 9], "三等奖"),
            ([1, 2, 3, 4, 8], [6, 7], "三等奖"),
            ([1, 2, 3, 4, 8], [6, 9], "四等奖"),
            ([1, 2, 3, 4, 8], [8, 9], "五等奖"),
            ([1, 2, 3, 8, 9], [6, 7], "五等奖"),
            ([1, 2, 3, 8, 9], [6, 8], "六等奖"),
            ([1, 2, 8, 9, 10], [6, 7], "六等奖"),
            ([1, 2, 3, 8, 9], [8, 9], "七等奖"),
            ([1, 2, 8, 9, 10], [6, 8], "七等奖"),
            ([1, 8, 9, 10, 11], [6, 7], "七等奖"),
            ([8, 9, 10, 11, 12], [6, 7], "七等奖"),
            ([8, 9, 10, 11, 12], [8, 9], "未中奖")
        ]
        for (front, back, expected) in cases {
            let hit = LotteryRules.hit(ticket: ticket(.dlt, front: front, back: back), draw: draw)
            XCTAssertEqual(hit.level, expected, "front=\(front) back=\(back)")
        }
    }

    func testAmountComesFromDrawNotHardcoded() {
        var draw = dltDraw()
        draw.prizeAmounts["三等奖"] = 5000
        let hit = LotteryRules.hit(
            ticket: ticket(.dlt, front: [1, 2, 3, 4, 5], back: [8, 9]), draw: draw
        )
        XCTAssertEqual(hit.amount, 5000, "同一奖级、不同奖池，金额必须跟着当期接口走")
    }

    func testLegacyIssuesAreNotCompared() {
        let legacy = ssqDraw(issue: "2026013")
        let hit = LotteryRules.hit(
            ticket: ticket(.ssq, front: [1, 2, 3, 4, 5, 6], back: [7]), draw: legacy
        )
        XCTAssertEqual(hit.level, "未核对")
        XCTAssertNotNil(hit.note)
    }

    func testLegacyChaseResultWithoutDrawDateStillDecodes() throws {
        struct LegacyResult: Encodable {
            let ticketID: UUID
            let game: LotteryGame
            let issue: String
            let hit: LotteryHit
            let checkedAt: Date
        }
        let legacy = LegacyResult(ticketID: UUID(), game: .ssq, issue: "2026138",
                                  hit: .none, checkedAt: Date(timeIntervalSince1970: 0))
        let decoded = try JSONDecoder().decode(ChaseResult.self, from: JSONEncoder().encode(legacy))
        XCTAssertNil(decoded.drawDate, "旧版本记录没有 drawDate，不能因此整体解码失败")
    }
}
