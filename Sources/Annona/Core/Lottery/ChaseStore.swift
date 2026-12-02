import Foundation

/// 追号单与比对历史的本地持久化。
///
/// 不存任何购彩/支付信息——这里只是「我关注的号码」和「官方开奖结果的比对记录」，
/// 工具属性止步于查号，不碰下单。
@MainActor
final class ChaseStore: ObservableObject {

    static let shared = ChaseStore()

    @Published private(set) var tickets: [ChaseTicket] = []
    @Published private(set) var results: [ChaseResult] = []

    private let defaults = AppDefaults.shared
    private let ticketsKey = "lotteryChaseTickets"
    private let resultsKey = "lotteryChaseResults"
    private let maxResults = 300

    private init() {
        if let data = defaults.data(forKey: ticketsKey),
           let list = try? JSONDecoder().decode([ChaseTicket].self, from: data) {
            tickets = list.filter(\.isValid)
        }
        if let data = defaults.data(forKey: resultsKey),
           let list = try? JSONDecoder().decode([ChaseResult].self, from: data) {
            results = Array(list.suffix(maxResults))
        }
    }

    /// 返回 nil 表示添加成功，否则返回给用户看的校验提示
    func add(game: LotteryGame, front: [Int], back: [Int]) -> String? {
        let ticket = ChaseTicket(game: game, front: front, back: back)
        if let error = ticket.validationError { return error }
        tickets.append(ticket)
        saveTickets()
        return nil
    }

    func remove(_ id: UUID) {
        tickets.removeAll { $0.id == id }
        saveTickets()
    }

    func toggle(_ id: UUID) {
        guard let index = tickets.firstIndex(where: { $0.id == id }) else { return }
        tickets[index].enabled.toggle()
        saveTickets()
    }

    func clearResults() {
        results = []
        defaults.removeObject(forKey: resultsKey)
    }

    /// 落盘比对记录。按 ticket+game+issue 去重，避免重复刷新造成同一期显示两条。
    func record(_ incoming: [ChaseResult]) {
        guard !incoming.isEmpty else { return }
        var seen = Set(results.map(\.id))
        for item in incoming where !seen.contains(item.id) {
            results.append(item)
            seen.insert(item.id)
        }
        if results.count > maxResults {
            results = Array(results.suffix(maxResults))
        }
        defaults.set(try? JSONEncoder().encode(results), forKey: resultsKey)
    }

    func tickets(for game: LotteryGame) -> [ChaseTicket] {
        tickets.filter { $0.game == game }
    }

    func results(for game: LotteryGame) -> [ChaseResult] {
        results.filter { $0.game == game }
            .sorted {
                let a = Int($0.issue) ?? 0
                let b = Int($1.issue) ?? 0
                if a == b { return $0.checkedAt > $1.checkedAt }
                return a > b
            }
    }

    func result(for ticket: ChaseTicket, issue: String) -> ChaseResult? {
        results.first { $0.ticketID == ticket.id && $0.issue == issue }
    }

    private func saveTickets() {
        defaults.set(try? JSONEncoder().encode(tickets), forKey: ticketsKey)
    }
}
