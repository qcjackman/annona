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

        // 调价日历诊断放在最前，避免先跑一遍价格源造成冗余请求。
        if CommandLine.arguments.contains("--probe-calendar") {
            print("--- 调价日历（主备源合并）---")
            let entries = (try? await FuelCalendar.fetchEntriesWithFallback()) ?? []
            if entries.isEmpty {
                print("  ❌ 主备源均不可用")
                exit(1)
            }
            for e in entries.prefix(10) {
                print("  \(FuelCalendar.mmdd(e.date)) \(e.weekday)  \(e.isPending ? "未公布" : FuelCalendar.shortResult(e.result))")
            }
            let q = FuelCalendar.makeQuote(entries, now: .now)
            print("  → 下次窗口 \(q.value.map { "\(Int($0)) 天" } ?? "nil")｜note=\(q.note ?? "nil")")
            let hasPending = entries.contains { $0.isPending }
            let hasPublished = entries.contains { !$0.isPending }
            print("  完整性：已公布=\(hasPublished) 未公布=\(hasPending)")
            exit(hasPending && hasPublished ? 0 : 1)
        }

        var providers: [QuoteProvider] = []
        if CommandLine.arguments.contains("--probe-fallback") {
            // 诊断模式：只跑备源，验证主源挂掉时它能否补位
            providers.append(AbapiOilProvider())
        } else {
            // 默认两个源都跑：CI 每周同时监控主源与备源的健康，
            // 任何一个挂了都能在探针里看到（而不是等主源故障才发现备源也失效）。
            providers.append(SoyoujiaOilProvider())   // 主源：4 标号 + 历史序列
            providers.append(AbapiOilProvider())      // 备源：4 标号（无涨跌/历史）
        }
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
        // 【为什么不能按「距今几天」判定】
        // 成品油价格每 10 个工作日才调一次，调价间隙内价格本就不变，
        // 页面「数据更新于」停在上一轮调价日是完全正常的。曾硬编码「距今 >1 天即失败」，
        // 结果整个调价间隙（约两周）每天都在误报故障。
        //
        // 【正确判据】与调价日历交叉验证：
        // 页面的数据日期必须 >= 最近一次「已公布」的调价日。若早于该日，说明漏了最新一轮。
        // 这用的是同一个 A 级源的日历页，不依赖第三方对照，也不会跟着别人一起错。
        // 诊断模式只验证备源能否抓到价格，不做新鲜度校验：
        // 备源本身没有「数据生效日」字段（日期由 AppState 用调价日历推导），
        // 单独跑时无法自证日期，强行校验会产生误导性失败。
        if CommandLine.arguments.contains("--probe-fallback") {
            print("")
            print("--- 备源诊断模式：跳过新鲜度校验（日期由 AppState 注入）---")
            print("")
            print("--- \(ok) 个源成功 / \(failed) 个失败 ---")
            exit(failed == 0 ? 0 : 1)
        }

        print("")
        print("--- 油价新鲜度校验 ---")
        var freshnessFailed = false
        do {
            let main = try await SoyoujiaOilProvider()
                .fetch(context: FetchContext(province: "上海", now: .now))
            let tz = TimeZone(identifier: "Asia/Shanghai")!
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            f.timeZone = tz

            if let stamp = main.first(where: { $0.id == .fuel92 })?.timestamp {
                let comps = Calendar.current.dateComponents(in: tz, from: stamp)
                let fromPage = (comps.hour ?? 1) == 0 && (comps.minute ?? 1) == 0
                let origin = fromPage ? "来自页面解析" : "⚠️ 解析失败，回退为当前时间"
                print("  数据日期：\(f.string(from: stamp))（\(origin)）")

                if !fromPage {
                    print("  ❌ 无法确认数据日期，视为不可信")
                    freshnessFailed = true
                } else {
                    let today = Calendar.current.startOfDay(for: .now)
                    let entries = try? await FuelCalendar.fetchEntries()
                    let lastPublished = entries?
                        .filter { !$0.isPending && Calendar.current.startOfDay(for: $0.date) <= today }
                        .map(\.date).max()

                    if let expected = lastPublished {
                        print("  最近已公布调价日：\(f.string(from: expected))")
                        // Date 均为北京时间当日 00:00，可直接比较
                        if Calendar.current.startOfDay(for: stamp) >= Calendar.current.startOfDay(for: expected) {
                            print("  ✅ 数据日期已覆盖最近一轮调价，数据新鲜")
                        } else {
                            print("  ❌ 数据日期早于最近调价日，源可能停更或漏了最新一轮")
                            freshnessFailed = true
                        }
                    } else {
                        // 日历页暂时拿不到时不误判：油价源本身解析正常，不能因辅助校验失败而报故障
                        let days = Calendar.current.dateComponents([.day], from: stamp, to: .now).day ?? 0
                        print("  ⚠️ 调价日历不可用，无法交叉验证；数据日期距今 \(days) 天（跳过判定，不算失败）")
                    }
                }
            } else {
                print("  ❌ 未取到油价数据日期")
                freshnessFailed = true
            }

            for q in main where [.fuel92, .fuel95, .fuel98, .diesel0].contains(q.id) {
                let d = q.change.map { String(format: "%+.2f", $0) } ?? "nil"
                let s = q.change == nil ? "" : (abs(q.change!) < 0.005 ? "持平" : (q.change! < 0 ? "降" : "涨"))
                print("  \(q.id.rawValue)\t值 \(q.value.map { String(format: "%.2f", $0) } ?? "nil") 元/升\tΔ\(d)\(s.isEmpty ? "" : " " + s)\t\(q.state.rawValue)")
            }
        } catch {
            print("  ❌ \(error.localizedDescription)")
            freshnessFailed = true
        }
        if freshnessFailed { failed += 1 }
        print("")

        print("--- \(ok) 个源成功 / \(failed) 个失败 ---")
        exit(failed == 0 ? 0 : 1)
    }
}
