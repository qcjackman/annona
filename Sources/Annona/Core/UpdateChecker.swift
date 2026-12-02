import Foundation
import AppKit

/// 检查更新：查 GitHub Releases 的最新 tag，与本机版本比对；
/// 检测到新版本后可自动下载、校验并安装（见 `UpdateInstaller`）。
///
/// ## 为什么不用 Sparkle
///
/// Sparkle 能做「一键静默安装」，但它要求：
/// - 引入 framework（本项目目前零依赖）
/// - 维护一对 EdDSA 密钥，私钥要放进 CI secrets
/// - 托管 `appcast.xml`（要么 GitHub Pages，要么 Releases 附件）
/// - 包必须是公证过的签名包才能顺利替换
///
/// 本项目走 ad-hoc 签名 + GitHub Release 分发。这里用 GitHub API 提供的资产 sha256
/// 作为校验根，再核对包内版本 / Bundle ID / 签名，最后原子替换，效果等价于
/// Sparkle 的核心链路，但不需要额外依赖；代价是安装目标必须在当前用户可写目录
/// （本机 /Applications 对 admin 组可写）。
@MainActor
final class UpdateChecker: ObservableObject {

    /// 全局单例：启动时的自动检查与设置页的状态显示必须是同一个实例
    static let shared = UpdateChecker()

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        case downloading(version: String, progress: Double)
        case installing(version: String)
        case installed(version: String)
        /// 装好了但自动启动新实例失败，让用户自己点开
        case needsRestart(version: String)
        /// 仓库还没发布过任何 release（404）
        case notPublished
        case failed(String)
        case installFailed(String)

        var text: String {
            switch self {
            case .idle:                          return "尚未检查"
            case .checking:                      return "正在检查…"
            case .upToDate:                      return "已是最新版本"
            case .available(let v, _):           return "有新版本 \(v)"
            case .downloading(let v, let p):     return "正在下载 \(v)：\(Int(p * 100))%"
            case .installing(let v):             return "正在安装 \(v)…"
            case .installed(let v):              return "已安装 \(v)，正在重新启动…"
            case .needsRestart(let v):           return "已安装 \(v)，请手动打开 Annona"
            case .notPublished:                  return "尚未发布正式版本"
            case .failed(let reason):            return "检查失败：\(reason)"
            case .installFailed(let reason):     return "安装失败：\(reason)"
            }
        }

        /// 是否处在不能重复发起检查/安装的忙碌状态
        var isBusy: Bool {
            switch self {
            case .checking, .downloading, .installing: return true
            default: return false
            }
        }
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var lastCheckedAt: Date?

    /// 自动检查：每天最多一次。默认开启。
    @Published var autoCheck: Bool = AppDefaults.shared
        .object(forKey: "autoCheckUpdate") as? Bool ?? true {
        didSet {
            AppDefaults.shared.set(autoCheck, forKey: "autoCheckUpdate")
        }
    }

    /// 检测到新版本后自动下载并安装，安装完自动重启。默认开启。
    /// 关闭后只提示并给出「安装」按钮，由用户点。
    @Published var autoInstall: Bool = AppDefaults.shared
        .object(forKey: "autoInstallUpdate") as? Bool ?? true {
        didSet {
            AppDefaults.shared.set(autoInstall, forKey: "autoInstallUpdate")
        }
    }

    private let defaults = AppDefaults.shared
    private let lastCheckKey = "lastUpdateCheck"
    private var pending: UpdatePackage?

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
        guard !status.isBusy else { return }
        status = .checking

        do {
            let package = try await UpdateInstaller.fetchLatest()
            if Self.isNewer(package.version, than: AppInfo.version) {
                pending = package
                status = .available(version: package.version, url: package.pageURL)
                markChecked()
                // 用户明确要「检测到就自动装」：这里不再等一次点击。
                // 失败会落到 .installFailed，下载页入口始终保留。
                if autoInstall { await install() }
            } else {
                pending = nil
                status = .upToDate
                markChecked()
            }
        } catch let error as UpdateLookupError where error == .notPublished {
            status = .notPublished
            markChecked()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// 下载 + 校验 + 安装 + 重启。可由 `check()` 自动触发，也可由设置页手动点。
    func install() async {
        guard let package = pending else {
            status = .installFailed("没有可安装的更新，请先检查")
            return
        }
        guard case .available = status else { return }

        status = .downloading(version: package.version, progress: 0)
        do {
            try await UpdateInstaller.perform(package, target: Bundle.main.bundleURL) { [weak self] fraction in
                // perform 是非隔离的 async，回调可能不在主actor上，显式跳回来改状态
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if fraction >= 0.85 {
                        self.status = .installing(version: package.version)
                    } else if case .downloading = self.status {
                        self.status = .downloading(version: package.version, progress: fraction)
                    }
                }
            }
            status = .installed(version: package.version)
            pending = nil

            if UpdateInstaller.relaunch(Bundle.main.bundleURL) {
                // 给新实例一点启动时间再退出旧进程，避免菜单栏图标出现空档
                try? await Task.sleep(for: .milliseconds(400))
                NSApp.terminate(nil)
            } else {
                // 安装成功但起不来新实例：绝不退出旧进程，否则菜单栏会直接消失
                status = .needsRestart(version: package.version)
            }
        } catch {
            status = .installFailed(error.localizedDescription)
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
