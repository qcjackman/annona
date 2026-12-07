import XCTest
@testable import Annona

/// 通知文案的语气契约：说人话、短、不出现「比对到中奖」这类机械措辞。
final class NotificationCopyTests: XCTestCase {

    func testLotteryWinCopy() {
        XCTAssertEqual(NotificationCopy.lotteryWinTitle(.ssq), "双色球中奖啦")
        XCTAssertEqual(NotificationCopy.lotteryWinTitle(.dlt), "大乐透中奖啦")
        XCTAssertEqual(NotificationCopy.lotteryWinBody(issue: "2026138", count: 2),
                       "第 6138 期中了 2 注，快来看看！")
        XCTAssertEqual(NotificationCopy.lotteryWinBody(issue: "26137", count: 1),
                       "第 26137 期中了 1 注，快来看看！")
        XCTAssertEqual(NotificationCopy.lotteryWinBody(issue: "2026138",
                                                       date: "2026-12-01", count: 2),
                       "第 6138 期（12-01）中了 2 注，快来看看！")
        XCTAssertFalse(NotificationCopy.lotteryWinBody(issue: "2026138", count: 2).contains("比对"))
    }

    func testFuelChangeCopy() {
        XCTAssertEqual(NotificationCopy.fuelChangeTitle, "今天油价调整")
        XCTAssertEqual(NotificationCopy.fuelChangeBody, "新一轮油价已生效，来看看最新价格。")
    }
}
