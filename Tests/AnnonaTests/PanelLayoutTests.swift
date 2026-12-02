import XCTest
@testable import Annona

/// 面板高度上限的纯函数契约。
/// 「不出滚动条」的前提是上限既不虚高（超出安全区）也不虚低（无谓滚动）。
final class PanelLayoutTests: XCTestCase {

    func testTallScreenLeavesRoomForContent() {
        // 1000 - 48 安全边距（含 popover 外框）- 44 导航 = 908
        XCTAssertEqual(PanelLayout.limit(visibleHeight: 1000, header: 44), 908)
    }

    func testShortScreenShrinksLimit() {
        // 500 - 48 - 44 = 408，比写死的 640 更贴合小屏
        XCTAssertEqual(PanelLayout.limit(visibleHeight: 500, header: 44), 408)
    }

    func testVeryShortScreenKeepsUsableMinimum() {
        XCTAssertEqual(PanelLayout.limit(visibleHeight: 260, header: 100), 240,
                       "再矮也要留出可点击的最小高度")
    }

    func testFooterIsDeducted() {
        XCTAssertEqual(PanelLayout.limit(visibleHeight: 800, header: 44, footer: 32), 676)
    }
}
