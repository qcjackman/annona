import Foundation

/// 彩票模块状态：拉取近期开奖、按「最新已发布期号」增量比对追号、必要时通知。
///
/// 不按日历推算期号：休市、节假日、开奖延迟都会让推算错位；
/// 接口给出的最新已发布期号才是唯一可信的触发点。
@MainActor
final class LotteryState: ObservableObject {

    static let shared = LotteryState()

    @Published private(set) var draws: [LotteryGame: [LotteryDraw]] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var lastCompared: [LotteryGame: String] = [:]

    /// 用户关心的彩种。允许两个都关：此时首页不显示彩票卡，彩票页显示引导。
    @Published private(set) var visibleGames: Set<LotteryGame> = Set(LotteryGame.allCases)

    /// 每 20 分钟最多联网一次；开奖日当晚的轮询靠 startAutoCheck 驱动
    @Published var autoCheck: Bool = AppDefaults.shared
        .object(forKey: "lotteryAutoCheck") as? Bool ?? true {
        didSet {
            AppDefaults.shared.set(autoCheck, forKey: "lotteryAutoCheck")
            if autoCheck { startAutoCheck() } else { stopAutoCheck() }
        }
    }

    /// 中奖通知。仍需系统通知授权（与调价提醒共用同一授权）
    @Published var notifyOnWin: Bool = AppDefaults.shared
        .object(forKey: "lotteryNotifyOnWin") as? Bool ?? true {
        didSet {
            AppDefaults.shared.set(notifyOnWin, forKey: "lotteryNotifyOnWin")
            if notifyOnWin { NotificationManager.shared.requestAuthorizationIfNeeded() }
        }
    }

    private let defaults = AppDefaults.shared
    private let cacheKey = "lotteryDrawCache"
    private let comparedKey = "lotteryLastCompared"
    private let visibleKey = "lotteryVisibleGames"
    private let ttl: TimeInterval = 20 * 60
    private var pollTask: Task<Void, Never>?

    private struct FetchOutcome: Sendable {
        let game: LotteryGame
        let result: Result<[LotteryDraw], Error>
    }

    private init() {
        if let raw = defaults.array(forKey: visibleKey) as? [String] {
            // 空数组是用户主动全关，要保留；只有键不存在才默认全开
            visibleGames = Set(raw.compactMap(LotteryGame.init(rawValue:)))
        }
        if let data = defaults.data(forKey: cacheKey),
           let list = try? JSONDecoder().decode([LotteryDraw].self, from: data) {
            for game in LotteryGame.allCases {
                let batch = list.filter { $0.game == game }
                if !batch.isEmpty { draws[game] = batch }
            }
            lastRefresh = list.map(\.fetchedAt).max()
        }
        if let data = defaults.data(forKey: comparedKey),
           let map = try? JSONDecoder().decode([LotteryGame: String].self, from: data) {
            lastCompared = map
        }
    }

    // MARK: - 彩种可见性

    var enabledGames: [LotteryGame] {
        LotteryGame.allCases.filter { visibleGames.contains($0) }
    }

    var hasVisibleGames: Bool { !visibleGames.isEmpty }

    func setVisible(_ game: LotteryGame, _ visible: Bool) {
        if visible {
            visibleGames.insert(game)
        } else {
            visibleGames.remove(game)
        }
        defaults.set(visibleGames.map(\.rawValue).sorted(), forKey: visibleKey)
    }

    // MARK: - 刷新与比对

    func refreshIfNeeded(force: Bool = false) async {
        if !force, let last = lastRefresh,
           Date().timeIntervalSince(last) < ttl { return }
        await refresh(force: force)
    }

    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var outcomes: [FetchOutcome] = []
        let providers: [any LotteryProvider] = [SSQProvider(), DLTProvider()]
        await withTaskGroup(of: FetchOutcome.self) { group in
            for provider in providers {
                group.addTask {
                    do {
                        let batch = try await provider.fetchRecent(count: 5)
                        return FetchOutcome(game: provider.game, result: .success(batch))
                    } catch {
                        return FetchOutcome(game: provider.game, result: .failure(error))
                    }
                }
            }
            for await outcome in group { outcomes.append(outcome) }
        }

        var failures: [String] = []
        for outcome in outcomes {
            switch outcome.result {
            case .failure(let error):
                failures.append("\(outcome.game.displayName)：\(error.localizedDescription)")
            case .success(let batch):
                if !batch.isEmpty {
                    var refreshed = batch
                    for i in refreshed.indices { refreshed[i].fetchedAt = .now }
                    draws[outcome.game] = refreshed
                }
            }
        }
        lastError = failures.isEmpty ? nil : failures.joined(separator: "；")

        let all = draws.values.flatMap { $0 }
        if !all.isEmpty {
            defaults.set(try? JSONEncoder().encode(all), forKey: cacheKey)
            lastRefresh = .now
        }

        await compareNewIssues()
    }

    /// 每个彩种只对「尚无比对结果的追号」补比对。
    /// 用结果而非定时器判重，开奖延迟、休市、开奖后才加号都不会漏。
    func compareNow() async { await compareNewIssues() }

    private func compareNewIssues() async {
        var newResults: [ChaseResult] = []
        var winners: [(LotteryGame, String, Int)] = []

        // 关闭的彩种不比对、不通知；重新打开后按「该期有没有结果」会补上最新一期
        for game in LotteryGame.allCases where visibleGames.contains(game) {
            guard let latest = draws[game]?.first else { continue }

            // 按「这一期有没有结果」判断，而不是只看最新期号是否变过：
            // 用户在开奖后才添加追号，也必须立刻补上比对，不能永远漏掉这一期。
            let pending = ChaseStore.shared.tickets(for: game).filter { ticket in
                ticket.enabled && ChaseStore.shared.result(for: ticket, issue: latest.issue) == nil
            }
            guard !pending.isEmpty else { continue }

            for ticket in pending {
                let hit = LotteryRules.hit(ticket: ticket, draw: latest)
                newResults.append(ChaseResult(ticketID: ticket.id, game: game,
                                              issue: latest.issue, hit: hit,
                                              checkedAt: .now))
            }
            // 通知只在最新期号第一次出现时发；后来补加的追号不再重复打扰
            if lastCompared[game] != latest.issue, notifyOnWin {
                let winCount = newResults.filter {
                    $0.game == game && $0.issue == latest.issue && $0.hit.isWin
                }.count
                if winCount > 0 { winners.append((game, latest.issue, winCount)) }
            }
            lastCompared[game] = latest.issue
        }

        ChaseStore.shared.record(newResults)
        if !lastCompared.isEmpty {
            defaults.set(try? JSONEncoder().encode(lastCompared), forKey: comparedKey)
        }
        for (game, issue, count) in winners {
            await NotificationManager.shared.notifyLotteryWin(game: game, issue: issue, count: count)
        }
    }

    // MARK: - 后台轮询

    func startAutoCheck() {
        guard autoCheck else { return }
        stopAutoCheck()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10 * 60))
                guard let self, !Task.isCancelled else { return }
                await self.refreshIfNeeded()
            }
        }
    }

    func stopAutoCheck() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - 只读探针

    /// `Annona --probe-lottery`：真实拉取两个官方接口并校验，不写缓存、不比对、不通知。
    static func probe() async {
        let providers: [any LotteryProvider] = [SSQProvider(), DLTProvider()]
        var failed = false
        for provider in providers {
            do {
                let batch = try await provider.fetchRecent(count: 3)
                guard let latest = batch.first else {
                    print("\(provider.game.displayName)：无已开奖记录")
                    failed = true
                    continue
                }
                print("\(provider.game.displayName)：\(latest.issue) \(latest.date) \(latest.numbersText)")
                print("  奖级金额 \(latest.prizeAmounts.count) 项；规则版本 \(latest.ruleVersion.rawValue)")
                if provider.game == .ssq {
                    print("  福运奖：\(latest.fuYunActive ? "生效" : "未生效")")
                }
            } catch {
                print("\(provider.game.displayName) 失败：\(error.localizedDescription)")
                failed = true
            }
        }
        print(failed ? "探针结论：失败" : "探针结论：两彩种均可读取；未写入本地数据")
        exit(failed ? 1 : 0)
    }
}
