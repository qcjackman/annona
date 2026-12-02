import Foundation

/// 彩票数据源的公共错误。解析失败要明确暴露，不能静默返回空列表——
/// 「最近没有开奖」和「接口改版了」在界面上必须是两回事。
enum LotteryFetchError: LocalizedError {
    case invalidURL
    case http(Int)
    case api(String)
    case parse(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:        return "开奖接口地址无效"
        case .http(let code):    return "HTTP \(code)"
        case .api(let message):  return "接口返回：\(message)"
        case .parse(let reason): return "开奖数据无法识别：\(reason)"
        }
    }
}

protocol LotteryProvider: Sendable {
    var game: LotteryGame { get }
    func fetchRecent(count: Int) async throws -> [LotteryDraw]
}

// MARK: - 双色球（中国福彩网）

/// 官方前端接口：`findDrawNotice`。
///
/// robots.txt 写有 `Disallow: /*?*`，这是本项目唯一一处「robots 不放行但仍使用」的例外：
/// 它是站点自己前端调用的公开 JSON 接口，无需 key、无需登录，且是奖级金额的唯一权威来源。
/// 例外理由与替代源评估写在 docs/数据源实测.md。
struct SSQProvider: LotteryProvider {
    let game: LotteryGame = .ssq

    private static let endpoint = "https://www.cwl.gov.cn/cwl_admin/front/cwlkj/search/kjxx/findDrawNotice"
    private static let referer = "https://www.cwl.gov.cn/ygkj/wqkjgg/ssq/"

    func fetchRecent(count: Int) async throws -> [LotteryDraw] {
        let pageSize = min(max(count, 1), 100)
        guard let url = URL(string: "\(Self.endpoint)?name=ssq&pageNo=1&pageSize=\(pageSize)&systemType=PC") else {
            throw LotteryFetchError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Annona/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.referer, forHTTPHeaderField: "Referer")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LotteryFetchError.http(0) }
        guard http.statusCode == 200 else { throw LotteryFetchError.http(http.statusCode) }
        return try Self.parse(data)
    }

    private struct Response: Decodable {
        let state: Int
        let message: String?
        let result: [Record]?
    }

    private struct Record: Decodable {
        let code: String
        let date: String
        let red: String
        let blue: String
        let prizegrades: [Grade]?
        let fyjCount: String?
        let fyjMoney: String?
    }

    private struct Grade: Decodable {
        let type: Int
        let typemoney: String?
    }

    /// 纯函数，供 fixture 测试直接调用
    static func parse(_ data: Data) throws -> [LotteryDraw] {
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard decoded.state == 0 else {
            throw LotteryFetchError.api(decoded.message ?? "state=\(decoded.state)")
        }
        guard let records = decoded.result else {
            throw LotteryFetchError.parse("缺少 result")
        }
        return try records.map { record in
            let front = parseNumbers(record.red)
            let back = parseNumbers(record.blue)
            guard front.count == 6, front.allSatisfy({ (1...33).contains($0) }),
                  Set(front).count == 6 else {
                throw LotteryFetchError.parse("期号 \(record.code) 红球异常：\(record.red)")
            }
            guard back.count == 1, (1...16).contains(back[0]) else {
                throw LotteryFetchError.parse("期号 \(record.code) 蓝球异常：\(record.blue)")
            }
            guard isValidDate(record.date) else {
                throw LotteryFetchError.parse("期号 \(record.code) 日期异常：\(record.date)")
            }

            var amounts: [String: Int] = [:]
            let levelNames = ["", "一等奖", "二等奖", "三等奖", "四等奖", "五等奖", "六等奖"]
            for grade in record.prizegrades ?? [] where (1...6).contains(grade.type) {
                if let money = grade.typemoney.flatMap(Int.init), money > 0 {
                    amounts[levelNames[grade.type]] = money
                }
            }

            var fuYunActive = false
            if let raw = record.fyjCount, let count = Int(raw), count > 0 {
                fuYunActive = true
                amounts["福运奖"] = record.fyjMoney.flatMap(Int.init) ?? 5
            }

            let date = String(record.date.prefix(while: { $0 != "(" }))
            return LotteryDraw(game: .ssq, issue: record.code, date: date,
                               front: front, back: back,
                               prizeAmounts: amounts, fuYunActive: fuYunActive)
        }
    }

    private static func parseNumbers(_ raw: String) -> [Int] {
        raw.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " })
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    private static func isValidDate(_ raw: String) -> Bool {
        let date = String(raw.prefix(while: { $0 != "(" }))
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.date(from: date) != nil
    }
}

// MARK: - 超级大乐透（中国体彩网）

/// 官方网关：`getHistoryPageListV1.qry`，gameNo=85 是大乐透。
struct DLTProvider: LotteryProvider {
    let game: LotteryGame = .dlt

    private static let endpoint = "https://webapi.sporttery.cn/gateway/lottery/getHistoryPageListV1.qry"
    private static let referer = "https://www.lottery.gov.cn/dlt/"

    func fetchRecent(count: Int) async throws -> [LotteryDraw] {
        let pageSize = min(max(count, 1), 100)
        let query = "gameNo=85&provinceId=0&pageSize=\(pageSize)&isVerify=1&pageNo=1"
        guard let url = URL(string: "\(Self.endpoint)?\(query)") else {
            throw LotteryFetchError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Annona/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.referer, forHTTPHeaderField: "Referer")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LotteryFetchError.http(0) }
        guard http.statusCode == 200 else { throw LotteryFetchError.http(http.statusCode) }
        return try Self.parse(data)
    }

    private struct Response: Decodable {
        let success: Bool?
        let errorCode: String?
        let errorMessage: String?
        let value: Value?
    }

    private struct Value: Decodable {
        let list: [Record]?
    }

    private struct Record: Decodable {
        let lotteryDrawNum: String
        let lotteryDrawTime: String
        let lotteryDrawResult: String
        let lotteryDrawStatus: Int?
        let prizeLevelList: [Grade]?
    }

    private struct Grade: Decodable {
        let prizeLevel: String
        let stakeAmountFormat: String?
    }

    /// 纯函数，供 fixture 测试直接调用
    static func parse(_ data: Data) throws -> [LotteryDraw] {
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard decoded.success == true || decoded.errorCode == "0" else {
            throw LotteryFetchError.api(decoded.errorMessage ?? "success != true")
        }
        guard let records = decoded.value?.list else {
            throw LotteryFetchError.parse("缺少 value.list")
        }

        var draws: [LotteryDraw] = []
        for record in records {
            // 20 = 已开奖并核验。未开奖的期次接口也会返回，绝不能当成结果比对。
            if let status = record.lotteryDrawStatus, status != 20 { continue }

            let numbers = record.lotteryDrawResult
                .split(whereSeparator: { $0 == " " || $0 == "," })
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard numbers.count == 7 else {
                throw LotteryFetchError.parse("期号 \(record.lotteryDrawNum) 号码数量异常")
            }
            let front = Array(numbers.prefix(5))
            let back = Array(numbers.suffix(2))
            guard front.allSatisfy({ (1...35).contains($0) }), Set(front).count == 5 else {
                throw LotteryFetchError.parse("期号 \(record.lotteryDrawNum) 前区异常")
            }
            guard back.allSatisfy({ (1...12).contains($0) }), Set(back).count == 2 else {
                throw LotteryFetchError.parse("期号 \(record.lotteryDrawNum) 后区异常")
            }

            var amounts: [String: Int] = [:]
            for grade in record.prizeLevelList ?? [] {
                // 「一等奖(追加)」是追加投注口径，不与基本投注混用
                guard !grade.prizeLevel.contains("追加") else { continue }
                if let money = grade.stakeAmountFormat.flatMap(Int.init), money > 0 {
                    amounts[grade.prizeLevel] = money
                }
            }
            draws.append(LotteryDraw(game: .dlt, issue: record.lotteryDrawNum,
                                     date: record.lotteryDrawTime,
                                     front: front, back: back, prizeAmounts: amounts))
        }
        return draws.sorted { (Int($0.issue) ?? 0) > (Int($1.issue) ?? 0) }
    }
}
