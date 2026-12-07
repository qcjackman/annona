import XCTest
@testable import Annona

/// 菜单栏显示模式的持久化契约。
///
/// 回归场景：用户选了 Logo，退出 App 再打开，菜单栏却回到指标轮播。
/// 根因是启动时 `loadConfig()` 先给其他 @Published 配置赋值，触发的 didSet
/// 把磁盘上的 displayMode 提前写成默认值，之后才去读它。
final class AppStatePersistenceTests: XCTestCase {

    private let defaults = AppDefaults.shared
    private let keys = ["menuBarDisplayMode", "pinnedIDs", "visibleMetricIDs",
                        "rotationInterval", "province"]
    private var snapshot: [String: Any?] = [:]

    override func setUp() {
        super.setUp()
        for key in keys {
            snapshot[key] = defaults.object(forKey: key)
            defaults.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        for (key, value) in snapshot {
            if let value {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        super.tearDown()
    }

    func testLogoModeSurvivesRestart() async {
        await MainActor.run {
            // 真实用户之前多选过轮播项，磁盘上还有其他配置；
            // 这些配置的 didSet 会在加载显示模式之前先写一次 saveConfig()
            defaults.set(MenuBarDisplayMode.logo.rawValue, forKey: "menuBarDisplayMode")
            defaults.set([MetricID.fuel92.rawValue, MetricID.fuel95.rawValue], forKey: "pinnedIDs")
            defaults.set([MetricID.fuel92.rawValue, MetricID.fuel95.rawValue, MetricID.fuel98.rawValue], forKey: "visibleMetricIDs")
            let state = AppState()
            XCTAssertEqual(state.menuBarDisplayMode, .logo,
                           "启动时读到的应是用户上次选的 Logo，而不是默认指标轮播")
            XCTAssertEqual(defaults.string(forKey: "menuBarDisplayMode"), "logo",
                           "加载其他配置时不能把已保存的显示模式覆盖掉")
            state.stopRotation()
        }
    }

    func testMetricsModeSurvivesRestartWithOtherConfig() async {
        await MainActor.run {
            defaults.set(MenuBarDisplayMode.metrics.rawValue, forKey: "menuBarDisplayMode")
            defaults.set([MetricID.fuel92.rawValue, MetricID.fuel95.rawValue], forKey: "pinnedIDs")
            defaults.set([MetricID.fuel92.rawValue, MetricID.fuel95.rawValue, MetricID.fuel98.rawValue], forKey: "visibleMetricIDs")
            defaults.set(TimeInterval(8), forKey: "rotationInterval")
            let state = AppState()
            XCTAssertEqual(state.menuBarDisplayMode, .metrics)
            XCTAssertEqual(state.rotationInterval, 8)
            XCTAssertEqual(state.pinnedIDs, [.fuel92, .fuel95])
            state.stopRotation()
        }
    }

    func testSwitchingModeAfterLaunchPersistsImmediately() async {
        await MainActor.run {
            let state = AppState()
            state.menuBarDisplayMode = .logo
            XCTAssertEqual(defaults.string(forKey: "menuBarDisplayMode"), "logo")
            state.menuBarDisplayMode = .metrics
            XCTAssertEqual(defaults.string(forKey: "menuBarDisplayMode"), "metrics")
            state.stopRotation()
        }
    }

    func testUnknownDisplayModeFallsBackToMetrics() async {
        await MainActor.run {
            defaults.set("unknown", forKey: "menuBarDisplayMode")
            let state = AppState()
            XCTAssertEqual(state.menuBarDisplayMode, .metrics)
            XCTAssertEqual(defaults.string(forKey: "menuBarDisplayMode"), "metrics",
                           "未知值按默认模式处理，并把默认值落盘")
            state.stopRotation()
        }
    }
}
