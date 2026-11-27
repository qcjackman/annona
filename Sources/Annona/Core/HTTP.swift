import Foundation

/// 国内行情接口大量使用 GBK/GB18030，直接按 UTF-8 解会乱码。
enum TextEncoding {
    static let gbk: String.Encoding = {
        let cf = CFStringEncodings.GB_18030_2000
        let ns = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cf.rawValue))
        return String.Encoding(rawValue: ns)
    }()

    static func decode(_ data: Data) -> String {
        if let s = String(data: data, encoding: gbk) { return s }
        if let s = String(data: data, encoding: .utf8) { return s }
        return ""
    }
}

/// 极简 HTTP。所有请求带超时；失败抛错，由上层降级。
enum HTTP {
    struct Failure: LocalizedError {
        let url: String
        let status: Int?
        let reason: String
        var errorDescription: String? {
            "\(url) → \(status.map(String.init) ?? "no status"): \(reason)"
        }
    }

    static func text(_ urlString: String,
                     referer: String? = nil,
                     timeout: TimeInterval = 8) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw Failure(url: urlString, status: nil, reason: "URL 非法")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            throw Failure(url: urlString, status: status, reason: "HTTP 非 200")
        }
        let body = TextEncoding.decode(data)
        guard !body.isEmpty else {
            throw Failure(url: urlString, status: status, reason: "响应为空")
        }
        return body
    }
}

/// 从 `var hq_str_xxx="a,b,c";` 里取出数组
enum QuoteLine {
    static func fields(from body: String, key: String) -> [String]? {
        guard let range = body.range(of: "hq_str_\(key)=\"") ?? body.range(of: "v_\(key)=\"") else {
            return nil
        }
        let rest = body[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let payload = rest[..<end]
        guard !payload.isEmpty else { return nil }
        return payload.components(separatedBy: ",")
    }

    static func double(_ fields: [String], _ index: Int) -> Double? {
        guard index < fields.count else { return nil }
        let raw = fields[index].trimmingCharacters(in: .whitespaces)
        guard let value = Double(raw), value.isFinite else { return nil }
        return value
    }
}
