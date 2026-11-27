import Foundation

/// CLI 探针：`Annona --probe`
///
/// 一次性跑所有真实数据源并把结果打到 stdout，用于：
/// 1. 开发时验证接口是否还活着（比开 App 看界面快得多）
/// 2. CI 里做「数据源健康检查」，失败就自动开 issue
///
/// 出于同样的目的，它不依赖任何 UI。
enum Probe {

    static func run() async {
        let stamp = ISO8601DateFormatter().string(from: .now)
        print("# Annona 数据源探针 \(stamp)")

        var providers: [QuoteProvider] = [
            SoyoujiaOilProvider(),   // 油价主源
            FuelEventProvider(),     // 调价日历
            GoldApiProvider(),
            EcbFxProvider(),
            SinaGoldProvider(),      // B 级：交易所官方牌价（默认关闭，仅探针验证）
            TencentGoldProvider(),
            SGEProvider()
        ]
        // `--mock` 时把演示数据源也跑一遍，用于回归检查（例如涨跌符号写反）
        if CommandLine.arguments.contains("--mock") {
            providers.append(MockProvider(metricIDs: MetricID.allCases))
        }

        var ok = 0
        var failed = 0

        for provider in providers {
            let name = String(describing: type(of: provider))
            do {
                let quotes = try await provider.fetch(
                    context: FetchContext(province: "上海", now: .now)
                )
                for quote in quotes {
                    let spec = MetricCatalog.spec(quote.id)
                    let value = quote.value.map {
                        String(format: "%.\(spec.decimals)f", $0)
                    } ?? "nil"
                    let delta = quote.change.map { String(format: "%+.2f", $0) } ?? "nil"
                    let pct = quote.changePct.map { String(format: "%+.2f%%", $0) } ?? "nil"
                    let tag = quote.isMock ? "MOCK" : "OK  "
                    print("\(tag)  \(name)\t\(quote.id.rawValue)\t\(value)\tΔ\(delta)\t\(pct)\t\(quote.state.rawValue)")
                }
                ok += 1
            } catch {
                print("FAIL  \(name)\t\(error.localizedDescription)")
                failed += 1
            }
        }

        // 油价新鲜度校验。
        //
        // 不再用第二家网站做对照（曾有源滞后一整轮调价，而那家本身也滞后，对照没有意义）。
        // 改为直接检查**数据日期**：油价每天都应更新，日期落后超过 1 天就说明源停了。
        // 这是不依赖第三方、也不会跟着别人一起错的检查。
        print("")
        print("--- 油价新鲜度校验 ---")
        var staleBy: Int? = nil
        do {
            let main = try await SoyoujiaOilProvider()
                .fetch(context: FetchContext(province: "上海", now: .now))
            let tz = TimeZone(identifier: "Asia/Shanghai")!
            if let stamp = main.first(where: { $0.id == .fuel92 })?.timestamp {
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd"
                f.timeZone = tz
                let comps = Calendar.current.dateComponents(in: tz, from: stamp)
                let fromPage = (comps.hour ?? 1) == 0 && (comps.minute ?? 1) == 0
                let days = Calendar.current.dateComponents([.day], from: stamp, to: .now).day ?? 0
                let origin = fromPage ? "来自页面解析" : "⚠️ 解析失败，回退为当前时间"
                print("  数据日期：\(f.string(from: stamp))（距今 \(days) 天，\(origin)）")
                staleBy = fromPage ? days : -1
                if !fromPage {
                    print("  ❌ 无法确认数据日期，视为不可信")
                } else if days > 1 {
                    print("  ❌ 数据日期落后 \(days) 天 —— 油价应每日更新，源可能已停更或改版")
                }
            }
            for q in main where [.fuel92, .fuel95, .fuel98, .diesel0].contains(q.id) {
                let d = q.change.map { String(format: "%+.2f", $0) } ?? "nil"
                let s = q.change == nil ? "" : (abs(q.change!) < 0.005 ? "持平" : (q.change! < 0 ? "降" : "涨"))
                print("  \(q.id.rawValue)\t值 \(q.value.map { String(format: "%.2f", $0) } ?? "nil") 元/升\tΔ\(d)\(s.isEmpty ? "" : " " + s)\t\(q.state.rawValue)")
            }
        } catch {
            print("  ❌ \(error.localizedDescription)")
            staleBy = -1
        }
        if let stale = staleBy, stale > 1 || stale < 0 { failed += 1 }
        print("")

        print("--- \(ok) 个源成功 / \(failed) 个失败 ---")
        exit(failed == 0 ? 0 : 1)
    }
}
