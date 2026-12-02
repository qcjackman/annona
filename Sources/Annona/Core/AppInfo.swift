import Foundation

/// 应用自身的静态信息（版本、仓库地址等）
enum AppInfo {

    /// 「0.1.0」。
    ///
    /// 直接用 SwiftPM 产物（没有 .app 包裹）运行时读不到 Info.plist，
    /// 此时返回 `dev` 而不是 `0.0.0`——后者看起来像版本号坏了，前者一眼就是开发环境。
    static var version: String {
        guard let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !v.isEmpty else { return "dev" }
        return v
    }

    /// 「1」
    static var build: String {
        guard let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              !b.isEmpty else { return "—" }
        return b
    }

    /// 「0.1.0 (1)」
    static var versionWithBuild: String { "\(version) (\(build))" }

    static let displayName = "Annona"

    static let tagline = "盯油价，也盯开奖。常驻菜单栏的行情与追号看板。"

    /// GitHub 仓库（owner/repo）。更新检查与「问题反馈」都用它。
    ///
    /// 仓库还没发过 release 时，检查更新会拿到 404，
    /// 界面上明确显示「尚未发布正式版本」而不是含糊的失败。
    static let repo = "qcjackman/annona"

    static var repoURL: URL? { URL(string: "https://github.com/\(repo)") }
    static var releasesURL: URL? { URL(string: "https://github.com/\(repo)/releases") }
    static var issuesURL: URL? { URL(string: "https://github.com/\(repo)/issues") }

    static let license = "Apache-2.0"
    static let dataSourceName = "搜油价"
    static let dataSourceURL = URL(string: "https://www.soyoujia.cn/")
}
