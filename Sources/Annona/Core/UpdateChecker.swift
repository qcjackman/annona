import Foundation

/// 检查更新：查 GitHub Releases 的最新 tag，与本机版本比对。
///
/// ## 为什么不用 Sparkle
///
/// Sparkle 能做「一键静默安装」，但它要求：
/// - 引入 framework（本项目目前零依赖）
/// - 维护一对 EdDSA 密钥，私钥要放进 CI secrets
/// - 托管 `appcast.xml`（要么 GitHub Pages，要么 Releases 附件）
/// - 包必须是公证过的签名包才能顺利替换
///
/// 本项目走 ad-hoc 签名 + GitHub Release 分发，**自动安装本来就会被 Gatekeeper 拦一次**，
/// 用户反正要去系统设置点「仍要打开」。既然如此，不如把更新做成：
/// 「告诉你有新版 + 打开下载页」，让用户自己拖一次。少一层依赖，也少一处密钥要守。
///
/// 后续如果真要一键更新，再加 Sparkle 不迟——`UpdateChecker` 的接口不用改。
@MainActor
final class UpdateChecker: ObservableObject {

    /// 全局单例：启动时的自动检查与设置页的状态显示必须是同一个实例
    static let shared = UpdateChecker()

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        /// 仓库还没发布过任何 release（404）
        case notPublished
        case failed(String)

        var text: String {
            switch self {
            case .idle:                 return "尚未检查"
            case .checking:             return "正在检查…"
            case .upToDate:             return "已是最新版本"
            case .available(let v, _):  return "有新版本 \(v)"
            case .notPublished:         return "尚未发布正式版本"
            case .failed(let reason):   return "检查失败：\(reason)"
            }
        }
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var lastCheckedAt: Date?

    /// 自动检查：每天最多一次。默认开启。
    @Published var autoCheck: Bool = UserDefaults(suiteName: "com.shaun.annona")?
        .object(forKey: "autoCheckUpdate") as? Bool ?? true {
        didSet {
            UserDefaults(suiteName: "com.shaun.annona")?.set(autoCheck, forKey: "autoCheckUpdate")
        }
    }

    private let defaults = UserDefaults(suiteName: "com.shaun.annona") ?? .standard
    private let lastCheckKey = "lastUpdateCheck"

    private struct Release: Decodable {
        let tag_name: String
        let html_url: String
        let name: String?
        let body: String?
    }

    init() {
        if let stamp = defaults.object(forKey: lastCheckKey) as? Date {
            lastCheckedAt = stamp
        }
    }

    /// 启动时调用：距上次检查超过 24 小时才真的发请求
    func autoCheckIfNeeded() async {
        guard autoCheck else { return }
        if let last = lastCheckedAt, Date().timeIntervalSince(last) < 24 * 3600 { return }
        await check()
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking

        let urlString = "https://api.github.com/repos/\(AppInfo.repo)/releases/latest"
        guard let url = URL(string: urlString) else {
            status = .failed("仓库地址无效")
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Annona/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                status = .failed("无响应")
                return
            }

            // 404 = 仓库还没有任何 release，这是"尚未发布"，不是错误
            if http.statusCode == 404 {
                status = .notPublished
                markChecked()
                return
            }
            guard http.statusCode == 200 else {
                status = .failed("HTTP \(http.statusCode)")
                return
            }

            let release = try JSONDecoder().decode(Release.self, from: data)
            let remote = Self.normalize(release.tag_name)

            if Self.isNewer(remote, than: AppInfo.version),
               let page = URL(string: release.html_url) {
                status = .available(version: remote, url: page)
            } else {
                status = .upToDate
            }
            markChecked()
        } catch is DecodingError {
            status = .failed("返回格式无法识别")
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func markChecked() {
        lastCheckedAt = Date()
        defaults.set(lastCheckedAt, forKey: lastCheckKey)
    }

    // MARK: 版本比较

    /// `v0.2.0` → `0.2.0`
    /// nonisolated：纯函数，不访问实例状态，便于在任意上下文（含单元测试）调用。
    nonisolated static func normalize(_ tag: String) -> String {
        var s = tag.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        return s
    }

    /// 逐段比较，缺的段按 0 处理（`0.2` 视作 `0.2.0`）
    /// nonisolated：纯函数，不访问实例状态。
    nonisolated static func isNewer(_ remote: String, than local: String) -> Bool {
        // 本地版本不是数字（从 SwiftPM 产物直接跑时是 `dev`），无法比较。
        // 早期没挡住这一条，`dev` 被解析成 [0]，结果 0.1.0 > 0 判成「有新版本」——
        // 明明跑的就是最新版，却提示升级。
        guard local.first?.isNumber == true else { return false }

        let r = remote.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let l = local.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0
            let b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }
}
