import XCTest
@testable import Annona

/// Fixture 驱动的解析契约测试。
///
/// 解析层是最容易因上游改版而静默出错的部分（「日期新、价格旧」事故就是这么来的）。
/// 这些测试把真实站点结构存成 fixture，一旦解析规则失效立刻红灯，不必等到用户投诉。
final class ParsingTests: XCTestCase {

    // MARK: - Fixture 加载

    private func fixture(_ name: String) -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).html")
        return try! String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - OilProvider.parseCards

    func testParseCardsAllGrades() {
        let cards = SoyoujiaOilProvider.parseCards(fixture("province"))
        XCTAssertEqual(Set(cards.keys), Set(["92", "95", "98", "0"]),
                       "89# 不供应应被跳过，不能出现串卡")
        XCTAssertEqual(cards["92"]?.price, 7.98)
        XCTAssertEqual(cards["92"]?.change, -0.35, "降价幅度必须带负号")
        XCTAssertEqual(cards["95"]?.price, 8.54)
        XCTAssertEqual(cards["95"]?.change, 0.12, "涨价必须为正")
        XCTAssertEqual(cards["98"]?.price, 10.04)
        XCTAssertEqual(cards["98"]?.change, 0, "持平（无涨跌 span）应记为 0")
        XCTAssertEqual(cards["0"]?.price, 7.74)
        XCTAssertEqual(cards["0"]?.change, -0.36)
    }

    func testParseCardsSkipsUnsupplied89WithoutBleedingInto92() {
        // 回归：新疆/黑龙江的 89# 是「-」，曾因非贪婪匹配把 92# 价格串到 89#，
        // 导致 92# 变 nil。本测试锁定「89# 缺席且 92# 正确」。
        let cards = SoyoujiaOilProvider.parseCards(fixture("province"))
        XCTAssertNil(cards["89"], "不供应的标号不应出现在结果里")
        XCTAssertNotNil(cards["92"], "92# 必须有值，不能被 89# 的空卡吞掉")
        XCTAssertEqual(cards["92"]?.price, 7.98)
    }

    func testLabelKey() {
        XCTAssertEqual(SoyoujiaOilProvider.labelKey("92汽油"), "92")
        XCTAssertEqual(SoyoujiaOilProvider.labelKey("0柴油"), "0")
        XCTAssertEqual(SoyoujiaOilProvider.labelKey("-10柴油"), "-10")
        XCTAssertNil(SoyoujiaOilProvider.labelKey("汽油"))
    }

    // MARK: - OilProvider.dataDate

    func testDataDateToleratesInnerSpan() {
        // 回归：日期被 <span> 包住，正则不容忍标签会静默回退为 now（当天恰好又是数据日期，极难发现）
        let date = SoyoujiaOilProvider.dataDate(fixture("province"))
        XCTAssertNotNil(date, "必须容忍日期与数字之间的 HTML 标签")
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        XCTAssertEqual(f.string(from: date!), "2026-11-27")
    }

    func testDataDateReturnsNilWhenAbsent() {
        XCTAssertNil(SoyoujiaOilProvider.dataDate("<html>没有日期</html>"))
    }

    // MARK: - OilProvider.parseHistory

    func testParseHistory() {
        let history = SoyoujiaOilProvider.parseHistory(fixture("province"))
        XCTAssertEqual(history.count, 2, "应解析出两个调价日")
        XCTAssertEqual(history[0]["92"], 7.98, "第一行为最新调价")
        XCTAssertEqual(history[1]["92"], 8.33, "第二行为上一轮")
        XCTAssertEqual(history[0]["95"], 8.54)
        // 不供应（-）的格子不应产生数值
        XCTAssertNil(history[0]["-10"])
    }

    // MARK: - OilProvider.parseNationTable

    func testParseNationTable() {
        let table = SoyoujiaOilProvider.parseNationTable(fixture("nation"))
        XCTAssertEqual(table.count, 4)
        let beijing = table.first { $0.name == "北京" }
        XCTAssertEqual(beijing?.p92, 8.02)
        XCTAssertEqual(beijing?.p95, 8.54)
        let xinjiang = table.first { $0.name == "新疆" }
        XCTAssertEqual(xinjiang?.p92, 7.82)
        XCTAssertNil(xinjiang?.p98, "不供应的标号应为 nil，不能是 0")
    }

    // MARK: - NationRank

    func testNationRankOrderingAndSelf() {
        let table = SoyoujiaOilProvider.parseNationTable(fixture("nation"))
        let rank = NationRank.compute(table, province: "北京", metric: .fuel92)!
        XCTAssertEqual(rank.total, 4)
        XCTAssertEqual(rank.highest?.name, "海南", "从高到低，海南应第一")
        XCTAssertEqual(rank.lowest?.name, "新疆", "新疆应最低")
        XCTAssertEqual(rank.rankFromHigh, 2, "北京 8.02 应排第 2 贵")
        XCTAssertEqual(rank.selfEntry?.price, 8.02)
        XCTAssertGreaterThan(rank.spread, 1.3, "极差 = 9.13 - 7.82")
        XCTAssertEqual(rank.deltaFromAverage!, 8.02 - rank.average, accuracy: 0.0001)
    }

    func testNationRankSkipsMissingGrades() {
        let table = SoyoujiaOilProvider.parseNationTable(fixture("nation"))
        let rank98 = NationRank.compute(table, province: "北京", metric: .fuel98)!
        // 新疆 98# 不供应，应被排除，不参与排名与均价
        XCTAssertNil(rank98.sorted.first { $0.name == "新疆" })
        XCTAssertTrue(rank98.total <= 3)
    }

    // MARK: - FuelCalendar.parse

    func testCalendarParse() {
        let entries = FuelCalendar.parse(fixture("calendar"))
        XCTAssertEqual(entries.count, 5)
        XCTAssertTrue(entries[0].isPending, "12-25 未公布")
        XCTAssertTrue(entries[1].isPending)
        XCTAssertFalse(entries[2].isPending, "11-27 已公布")
        XCTAssertEqual(entries[2].weekday, "周五")
    }

    func testCalendarShortResult() {
        XCTAssertEqual(FuelCalendar.shortResult("汽油每吨下跌440元,柴油每吨下跌425元"),
                       "汽油↓440 元/吨", "只保留汽油，避免一行太长")
        XCTAssertEqual(FuelCalendar.shortResult("汽油每吨上涨345元"), "汽油↑345 元/吨")
        XCTAssertEqual(FuelCalendar.shortResult("不作调整"), "搁浅")
    }

    func testMakeQuoteUsesFirstPendingAsNext() {
        // 回归：不能只按 date >= today 筛，否则「今天刚生效的那一轮」会被当成下次，倒计时变 0
        let entries = FuelCalendar.parse(fixture("calendar"))
        let now = Self.date("2026-11-27", hour: 10)
        let quote = FuelCalendar.makeQuote(entries, now: now)
        XCTAssertEqual(quote.id, .fuelEvent)
        XCTAssertEqual(quote.value, 14, "从 11-27 到 12-11 是 14 天")
        XCTAssertTrue(quote.note?.contains("12-11") ?? false, "下次窗口应是第一个未公布的 12-11")
        XCTAssertTrue(quote.note?.contains("11-27") ?? false, "上次应是 11-27")
    }

    func testMakeQuoteAfterNextPublished() {
        // 12-12：12-11 已生效，下次应是 12-25，倒计时 13 天
        let entries = FuelCalendar.parse(fixture("calendar"))
        let now = Self.date("2026-12-12", hour: 10)
        let quote = FuelCalendar.makeQuote(entries, now: now)
        XCTAssertEqual(quote.value, 13)
        XCTAssertTrue(quote.note?.contains("12-25") ?? false)
    }

    func testHistoryIsNewestFirstAndExcludesPending() {
        let entries = FuelCalendar.parse(fixture("calendar"))
        let now = Self.date("2026-12-01", hour: 10)
        let history = FuelCalendar.history(entries, now: now)
        XCTAssertEqual(FuelCalendar.mmdd(history[0].date), "11-27", "最新已公布是 11-27")
        XCTAssertEqual(FuelCalendar.mmdd(history[1].date), "11-13", "按新→旧排序")
        XCTAssertFalse(history.contains { $0.isPending }, "未公布的不能进历史")
        XCTAssertEqual(history.count, 3, "12-25/12-11 未公布应被排除")
    }

    // MARK: - UpdateChecker 版本比较

    func testVersionNormalize() {
        XCTAssertEqual(UpdateChecker.normalize("v0.2.0"), "0.2.0")
        XCTAssertEqual(UpdateChecker.normalize("V1.0"), "1.0")
        XCTAssertEqual(UpdateChecker.normalize(" 0.1.0 "), "0.1.0")
    }

    func testIsNewer() {
        XCTAssertTrue(UpdateChecker.isNewer("0.2.0", than: "0.1.0"))
        XCTAssertTrue(UpdateChecker.isNewer("0.2", than: "0.2.0") == false, "缺段按 0，相等不算新")
        XCTAssertTrue(UpdateChecker.isNewer("1.0.0", than: "0.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer("0.1.0", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.2.0", than: "dev"), "dev 版本不做比较，避免误报升级")
    }

    // MARK: - 格式化

    func testQuoteFormatterValue() {
        XCTAssertEqual(QuoteFormatter.value(7.98, decimals: 2), "7.98")
        XCTAssertEqual(QuoteFormatter.value(nil, decimals: 2), "—")
        XCTAssertEqual(QuoteFormatter.value(Double.nan, decimals: 2), "—")
    }

    func testQuoteFormatterDelta() {
        let spec = MetricCatalog.spec(.fuel92)
        var down = Quote.unavailable(.fuel92)
        down.change = -0.35
        XCTAssertEqual(QuoteFormatter.delta(down, spec: spec), "↓0.35")
        var up = Quote.unavailable(.fuel92)
        up.change = 0.12
        XCTAssertEqual(QuoteFormatter.delta(up, spec: spec), "↑0.12")
        var flat = Quote.unavailable(.fuel92)
        flat.change = 0
        flat.state = .nochange
        XCTAssertEqual(QuoteFormatter.delta(flat, spec: spec), "持平")
    }

    func testPriceCurrencyInfer() {
        XCTAssertEqual(PriceCurrency.infer(from: "元/升"), .cny)
        XCTAssertEqual(PriceCurrency.infer(from: "USD/oz"), .usd)
        XCTAssertNil(PriceCurrency.infer(from: "%"))
        XCTAssertNil(PriceCurrency.infer(from: "天"))
    }

    // MARK: - 省份

    func testProvinceCoverage() {
        XCTAssertEqual(Province.all.count, 31, "必须覆盖 31 个省级行政区")
        XCTAssertTrue(Province.isValid("北京"))
        XCTAssertFalse(Province.isValid("北京市"), "不能带后缀，否则拼出 404 URL")
        XCTAssertFalse(Province.isValid("不存在"))
        XCTAssertEqual(Province.regionName(of: "新疆"), "西北")
        XCTAssertEqual(SoyoujiaOilProvider.slug(for: "陕西"), "shaanxi", "陕西是 shaanxi 不是 shanxi")
    }

    // MARK: - 工具

    private static func date(_ ymd: String, hour: Int) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        let base = f.date(from: ymd)!
        return Calendar.current.date(byAdding: .hour, value: hour, to: base)!
    }
}

// MARK: - AbapiOilProvider（A 级备选源 / fallback）

extension ParsingTests {

    func testAbapiParsePrices() {
        let prices = AbapiOilProvider.parsePrices(fixture("abapi-province"))
        XCTAssertNotNil(prices)
        XCTAssertEqual(prices?["92"], 8.02)
        XCTAssertEqual(prices?["95"], 8.54)
        XCTAssertEqual(prices?["98"], 10.04)
        XCTAssertEqual(prices?["0"], 7.74)
        XCTAssertNil(prices?["89"], "无 89# 卡不应凭空产生值")
    }

    func testAbapiLabelKey() {
        XCTAssertEqual(AbapiOilProvider.labelKey("92号汽油"), "92")
        XCTAssertEqual(AbapiOilProvider.labelKey("0号柴油"), "0")
        XCTAssertNil(AbapiOilProvider.labelKey("92汽油"), "必须有「号」字，防止误匹配导航")
    }

    func testAbapiSlugShaanxiSpecialCase() {
        // 主源陕西是 shaanxi，本站是 shanxi1（山西占 shanxi）——最容易踩的映射坑
        XCTAssertEqual(AbapiOilProvider.slug(for: "陕西"), "shanxi1")
        XCTAssertEqual(AbapiOilProvider.slug(for: "山西"), "shanxi")
        XCTAssertEqual(AbapiOilProvider.slug(for: "北京"), "beijing")
        XCTAssertEqual(AbapiOilProvider.slug(for: "黑龙江"), "heilongjiang")
    }

    func testAbapiSlugCoversAll31Provinces() {
        let missing = Province.all.filter { AbapiOilProvider.slug(for: $0) == $0 }
        XCTAssertTrue(missing.isEmpty, "所有省份都应有 slug 映射，缺失：\(missing)")
    }

    func testAbapiIgnoresJSRenderedHistory() {
        let prices = AbapiOilProvider.parsePrices(fixture("abapi-province"))
        // 页面里的 chartData 是 JS 变量，静态解析不应把它当成价格
        XCTAssertEqual(prices?.count, 4, "只解析四个价格卡，不被 script 里的 chartData 干扰")
    }
}

// MARK: - 调价日历双源（ttyjw + 小熊）

extension ParsingTests {

    func testTtyjwHistoryParse() {
        let entries = FuelCalendar.parseTtyjw(fixture("ttyjw-tiaozheng"))
        XCTAssertEqual(entries.count, 4)
        // 最新一条：汽油 -440 / 柴油 -425
        XCTAssertEqual(FuelCalendar.mmdd(entries[0].date), "11-27")
        XCTAssertTrue(entries[0].result.contains("汽油每吨下跌440元"), "应转成主源同构文案")
        XCTAssertTrue(entries[0].result.contains("柴油每吨下跌425元"))
        // 涨价：+ 345（符号与数字间有空格）
        XCTAssertTrue(entries[2].result.contains("汽油每吨上涨345元"))
        // 搁浅
        XCTAssertEqual(entries[3].result, "不作调整")
        XCTAssertTrue(entries[3].result.contains("不作调整"))
    }

    func testTtyjwChangeValue() {
        XCTAssertEqual(FuelCalendar.changeValue("-440 (-4.77%)"), -440)
        XCTAssertEqual(FuelCalendar.changeValue("+ 345 (+3.35%)"), 345)
        XCTAssertEqual(FuelCalendar.changeValue("0 (0%)"), 0)
        XCTAssertNil(FuelCalendar.changeValue("—"))
    }

    func testResultText() {
        XCTAssertEqual(FuelCalendar.resultText(gas: -440, diesel: -425),
                       "汽油每吨下跌440元,柴油每吨下跌425元")
        XCTAssertEqual(FuelCalendar.resultText(gas: 345, diesel: 335),
                       "汽油每吨上涨345元,柴油每吨上涨335元")
        XCTAssertEqual(FuelCalendar.resultText(gas: 0, diesel: 0), "不作调整")
    }

    func testTtyjwShortResultReuse() {
        // 备源文案必须能被主源的 shortResult 正确渲染（复用同一套 UI）
        let entries = FuelCalendar.parseTtyjw(fixture("ttyjw-tiaozheng"))
        XCTAssertEqual(FuelCalendar.shortResult(entries[0].result), "汽油↓440 元/吨")
        XCTAssertEqual(FuelCalendar.shortResult(entries[2].result), "汽油↑345 元/吨")
        XCTAssertEqual(FuelCalendar.shortResult(entries[3].result), "搁浅")
    }

    func testXiongNextEntry() {
        let entry = FuelCalendar.parseXiongNext(fixture("xiong-fprice"))
        XCTAssertNotNil(entry, "应解析出下次调价日期")
        XCTAssertTrue(entry!.isPending, "下次调价应是未公布")
        XCTAssertEqual(FuelCalendar.mmdd(entry!.date), "12-11")
        XCTAssertEqual(entry!.weekday, "周五")
    }

    func testMergePrefersPrimary() {
        let primary = [FuelCalendar.Entry(date: Self.date("2026-11-27", hour: 0),
                                          weekday: "周五",
                                          result: "汽油每吨下跌440元,柴油每吨下跌425元")]
        let backup = [FuelCalendar.Entry(date: Self.date("2026-11-27", hour: 0),
                                         weekday: "周五",
                                         result: "汽油每吨下跌999元"),
                      FuelCalendar.Entry(date: Self.date("2026-12-11", hour: 0),
                                         weekday: "周五",
                                         result: "未公布")]
        let merged = FuelCalendar.merge(primary, with: backup)
        XCTAssertEqual(merged.count, 2, "同日期不重复")
        let nov27 = merged.first { FuelCalendar.mmdd($0.date) == "11-27" }
        XCTAssertTrue(nov27!.result.contains("440"), "主源结果优先，不被备源覆盖")
        XCTAssertTrue(merged.contains { $0.isPending }, "补上了下次未公布")
    }
}

extension ParsingTests {

    func testBackupEntriesCarrySourceOverride() {
        let ttyjw = FuelCalendar.parseTtyjw(fixture("ttyjw-tiaozheng"))
        XCTAssertTrue(ttyjw.allSatisfy { $0.sourceOverride?.contains("备用源") == true },
                      "备源条目必须带来源标记，不能冒用主源署名")
        let xiong = FuelCalendar.parseXiongNext(fixture("xiong-fprice"))
        XCTAssertTrue(xiong?.sourceOverride?.contains("备用源") == true)
    }

    func testMakeQuotePropagatesSource() {
        let entries = FuelCalendar.parseTtyjw(fixture("ttyjw-tiaozheng"))
        let q = FuelCalendar.makeQuote(entries, now: Self.date("2026-12-01", hour: 10))
        XCTAssertNotNil(q.sourceOverride, "quote 应继承备源标记")
        XCTAssertTrue(q.sourceOverride?.contains("备用源") == true)
    }

    func testPrimarySourceHasNoOverride() {
        // 主源条目没有 sourceOverride，UI 会回落到 MetricSpec 的「搜油价」署名
        let entries = FuelCalendar.parse(fixture("calendar"))
        XCTAssertTrue(entries.allSatisfy { $0.sourceOverride == nil })
        let q = FuelCalendar.makeQuote(entries, now: Self.date("2026-11-27", hour: 10))
        XCTAssertNil(q.sourceOverride)
    }
}
