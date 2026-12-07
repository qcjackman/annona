import SwiftUI
import AppKit

/// 把面板离屏渲染成 PNG：`Annona --render-panel`
///
/// 为什么需要它：面板要点击菜单栏才能看到，而模拟点击需要「辅助功能」授权，
/// 自动化环境里往往拿不到。没有这个工具，UI 改动就只能靠推理——
/// 而「币种符号会不会把数字挤变形」这类问题，光看代码是判断不出来的。
///
/// 只在调试时使用，不参与正常运行。
@MainActor
enum PanelRenderer {

    static func render(to path: String = "/tmp/annona-panel.png") {
        let view = OverviewPanel(autoRefresh: false)
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }

    /// 用 NSHostingView 抓图，不用 ImageRenderer。
    ///
    /// `ImageRenderer` 不渲染 `ScrollView` 的内容（只画出滚动容器本身），
    /// 面板内容区正好是 ScrollView，用它只能得到一张空白面板。
    /// `cacheDisplay(in:to:)` 走的是真实绘制路径，能正确出图。
    private static func capture<V: View>(_ view: V, to path: String) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: Tokens.Size.panelWidth, height: 560)
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        if size.height > 1 { hosting.frame = NSRect(origin: .zero, size: size) }
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            print("创建位图失败")
            return
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else {
            print("编码失败")
            return
        }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            print("已渲染 \(path)  (\(rep.pixelsWide)×\(rep.pixelsHigh) px)")
        } catch {
            print("写盘失败：\(error.localizedDescription)")
        }
    }

    /// 详情页也渲染一张，用于检查大数字与符号的比例
    /// 省份浮层单独渲染（popover 无法离屏捕获，只能渲染内容本身）
    static func renderProvincePicker(to path: String) {
        let view = ProvincePicker(current: "北京", onSelect: { _ in })
            .background(Tokens.window)
        capture(view, to: path)
    }

    static func renderNationRank(to path: String) {
        let view = NationRankView()
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }

    static func renderLottery(to path: String) {
        let view = LotteryView()
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }

    /// 最近 100 期页面：检查列头、号码列宽度和长列表首屏
    static func renderLotteryHistory(game: LotteryGame = .ssq, to path: String) {
        let view = LotteryHistoryView(selection: .constant(game), onBack: {})
            .background(Tokens.window)
        capture(view, to: path)
    }

    static func renderSettings(to path: String) {
        let view = SettingsView()
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }

    /// 设置分类页里最长的一页，用来检查「下钻后」是否仍能一屏放下
    static func renderSettingsData(to path: String) {
        let view = SettingsView(page: .data)
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }

    static func renderDetail(_ id: MetricID, to path: String) {
        let view = DetailView(metricID: id, onBack: {})
            .environmentObject(AppState.shared)
            .background(Tokens.window)
        capture(view, to: path)
    }
}
