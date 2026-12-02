import Foundation
import CryptoKit

// MARK: - GitHub Releases 数据模型

/// Release 资产里自动安装真正需要的字段。GitHub API 从 2025 起为资产提供
/// `digest`（形如 `sha256:...`），这是由 GitHub 对上传字节计算出来的，
/// 比我们自己在 Release Notes 里手抄校验可靠得多——更新链路的安全根就在这里。
struct ReleaseAsset: Decodable {
    let name: String
    let size: Int64?
    let digest: String?
    let browser_download_url: String
}

struct GitHubRelease: Decodable {
    let tag_name: String
    let html_url: String
    let name: String?
    let body: String?
    let assets: [ReleaseAsset]
}

/// 一次待安装的更新：版本 + 发布页 + 已选定的资产。
struct UpdatePackage {
    let version: String
    let pageURL: URL
    let asset: ReleaseAsset
}

enum UpdateLookupError: LocalizedError, Equatable {
    case notPublished
    case invalidRepoURL
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .notPublished:      return "尚未发布正式版本"
        case .invalidRepoURL:    return "仓库或下载页地址无效"
        case .http(let code):    return "HTTP \(code)"
        }
    }
}

enum UpdateInstallError: LocalizedError {
    case noZipAsset
    case badAssetURL
    case missingDigest
    case badDigest(String)
    case digestMismatch(expected: String, actual: String)
    case sizeMismatch(expected: Int64, actual: Int)
    case httpStatus(Int)
    case commandFailed(String, String)
    case appNotFound
    case versionMismatch(expected: String, actual: String)
    case wrongBundleID(String)
    case signatureFailed(String)
    case notAppBundle(String)
    case notWritable(String)
    case replaceFailed(String)

    var errorDescription: String? {
        switch self {
        case .noZipAsset:
            return "发行版没有 zip 资产，请手动下载"
        case .badAssetURL:
            return "下载地址无效"
        case .missingDigest:
            return "资产缺少 sha256 校验值，已拒绝安装"
        case .badDigest(let raw):
            return "sha256 校验值格式非法：\(raw)"
        case .digestMismatch(let expected, let actual):
            return "sha256 不一致（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）"
        case .sizeMismatch(let expected, let actual):
            return "文件大小不符（期望 \(expected) 字节，实际 \(actual) 字节）"
        case .httpStatus(let code):
            return "下载失败：HTTP \(code)"
        case .commandFailed(let cmd, let output):
            return "\(cmd) 失败：\(output.isEmpty ? "无输出" : output)"
        case .appNotFound:
            return "压缩包里没有 Annona.app"
        case .versionMismatch(let expected, let actual):
            return "包内版本不符（期望 \(expected)，实际 \(actual)）"
        case .wrongBundleID(let bid):
            return "包内 Bundle ID 不符：\(bid)"
        case .signatureFailed(let reason):
            return "签名校验失败：\(reason)"
        case .notAppBundle(let path):
            return "安装目标不是 .app：\(path)"
        case .notWritable(let path):
            return "没有写入权限：\(path)"
        case .replaceFailed(let reason):
            return "替换失败：\(reason)"
        }
    }
}

// MARK: - 更新安装器

/// 从「查版本」到「替换正在运行的 App」的完整链路。
///
/// 安全顺序是硬约束，不能为了省事跳步：
/// 1. 从 GitHub API 取资产与其 sha256（`digest`）
/// 2. 下载后先校验 sha256 与大小，再落盘解压
/// 3. 校验包内版本 / Bundle ID / 代码签名
/// 4. 原子替换 + 备份，失败可回滚
///
/// 本项目是 ad-hoc 签名且未公证，下载的 zip 可能带 quarantine 属性；
/// 只在完成上述全部校验后移除该属性，否则 Gatekeeper 会让每次更新都卡在「仍要打开」。
enum UpdateInstaller {

    // MARK: 查版本与选资产

    static func fetchLatest() async throws -> UpdatePackage {
        let urlString = "https://api.github.com/repos/\(AppInfo.repo)/releases/latest"
        guard let url = URL(string: urlString) else { throw UpdateLookupError.invalidRepoURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Annona/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateLookupError.http(0) }
        if http.statusCode == 404 { throw UpdateLookupError.notPublished }
        guard http.statusCode == 200 else { throw UpdateLookupError.http(http.statusCode) }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard let asset = selectAsset(release.assets) else { throw UpdateInstallError.noZipAsset }
        guard let page = URL(string: release.html_url) else { throw UpdateLookupError.invalidRepoURL }

        return UpdatePackage(
            version: UpdateChecker.normalize(release.tag_name),
            pageURL: page,
            asset: asset
        )
    }

    /// 只认 zip：构建脚本固定产出 dmg + zip，zip 解开就是 Annona.app。
    /// dmg 要走 hdiutil 挂载，多一层失败面；没有 zip 时明确失败并给用户下载页兜底。
    nonisolated static func selectAsset(_ assets: [ReleaseAsset]) -> ReleaseAsset? {
        assets.first {
            $0.name.lowercased().hasSuffix(".zip")
                && $0.name.lowercased().hasPrefix("annona")
        } ?? assets.first { $0.name.lowercased().hasSuffix(".zip") }
    }

    /// `sha256:3c1ab9...` → `3c1ab9...`；格式不对就返回 nil，绝不降级为「不校验」。
    nonisolated static func sha256Hex(_ digest: String?) -> String? {
        guard let raw = digest?.lowercased(), raw.hasPrefix("sha256:") else { return nil }
        let hex = String(raw.dropFirst("sha256:".count))
        guard hex.count == 64, hex.allSatisfy(\.isHexDigit) else { return nil }
        return hex
    }

    // MARK: 下载与校验

    static func download(_ asset: ReleaseAsset,
                         progress: ((Double) -> Void)? = nil) async throws -> Data {
        guard let url = URL(string: asset.browser_download_url) else {
            throw UpdateInstallError.badAssetURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 180
        request.setValue("Annona/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateInstallError.httpStatus(0)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdateInstallError.httpStatus(http.statusCode)
        }

        let headerSize = http.value(forHTTPHeaderField: "Content-Length")
            .flatMap(Int.init).map(Int64.init) ?? -1
        let expectedSize = asset.size ?? headerSize

        var data = Data()
        for try await chunk in bytes {
            data.append(chunk)
            if expectedSize > 0 {
                progress?(min(1, Double(data.count) / Double(expectedSize)))
            }
        }

        if let size = asset.size, Int64(data.count) != size {
            throw UpdateInstallError.sizeMismatch(expected: size, actual: data.count)
        }

        guard let expected = sha256Hex(asset.digest) else {
            if asset.digest == nil {
                throw UpdateInstallError.missingDigest
            }
            throw UpdateInstallError.badDigest(asset.digest!)
        }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else {
            throw UpdateInstallError.digestMismatch(expected: expected, actual: actual)
        }
        return data
    }

    /// 解压并做内容级校验；返回临时目录里的 Annona.app。
    static func extractAndValidate(_ data: Data, version: String, in dir: URL) throws -> URL {
        let zip = dir.appendingPathComponent("Annona.zip")
        try data.write(to: zip, options: .atomic)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])

        let app = dir.appendingPathComponent("Annona.app")
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: plist.path) else {
            throw UpdateInstallError.appNotFound
        }
        guard let info = NSDictionary(contentsOfFile: plist.path) else {
            throw UpdateInstallError.appNotFound
        }
        let actual = info["CFBundleShortVersionString"] as? String ?? "未知"
        guard actual == version else {
            throw UpdateInstallError.versionMismatch(expected: version, actual: actual)
        }
        let bundleID = info["CFBundleIdentifier"] as? String ?? "未知"
        guard bundleID == AppDefaults.bundleID else {
            throw UpdateInstallError.wrongBundleID(bundleID)
        }
        do {
            try run("/usr/bin/codesign", ["--verify", "--strict", app.path])
        } catch {
            throw UpdateInstallError.signatureFailed(error.localizedDescription)
        }
        return app
    }

    // MARK: 安装

    /// 完整链路。target 传 Bundle.main.bundleURL；探针可以传临时路径做真安装演练。
    static func perform(_ package: UpdatePackage,
                        target: URL,
                        progress: ((Double) -> Void)? = nil) async throws {
        progress?(0.02)
        let data = try await download(package.asset, progress: progress)
        progress?(0.85)

        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let app = try extractAndValidate(data, version: package.version, in: dir)
        progress?(0.95)
        try replace(app, target: target, expectedVersion: package.version)

        // 记下「已成功安装的版本」，下次启动据此清理备份（见 cleanupBackupIfNeeded）
        AppDefaults.shared.set(package.version, forKey: "lastInstalledVersion")
        progress?(1)
    }

    /// 原子替换正在运行的 App，并把旧版留在同目录作为回滚点。
    static func replace(_ newApp: URL, target: URL, expectedVersion: String) throws {
        let fm = FileManager.default
        guard target.pathExtension == "app" else {
            throw UpdateInstallError.notAppBundle(target.path)
        }
        let parent = target.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else {
            throw UpdateInstallError.notWritable(parent.path)
        }

        // 仅在全部校验通过后移除下载隔离属性；否则每次更新都要去系统设置点「仍要打开」。
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        // 不用 replaceItemAt(backupItemName:)：实测 macOS 15 / APFS 上它不会生成备份，
        // 回滚点是假的。改成显式「旧版挪到备份 → 新版挪进目标」，全程同目录 rename。
        let backup = parent.appendingPathComponent("Annona.previous.app")
        let staging = parent.appendingPathComponent("Annona.incoming.app")
        defer { if fm.fileExists(atPath: staging.path) { try? fm.removeItem(at: staging) } }
        if fm.fileExists(atPath: staging.path) { try? fm.removeItem(at: staging) }
        if fm.fileExists(atPath: backup.path) { try? fm.removeItem(at: backup) }

        // 先复制到目标同目录（跨卷也安全），再两次 rename，窗口只有几十毫秒
        try fm.copyItem(at: newApp, to: staging)
        do {
            try fm.moveItem(at: target, to: backup)
        } catch {
            throw UpdateInstallError.replaceFailed("备份旧版失败：\(error.localizedDescription)")
        }
        do {
            try fm.moveItem(at: staging, to: target)
        } catch {
            restoreBackup(backup, to: target, fm: fm)
            throw UpdateInstallError.replaceFailed(error.localizedDescription)
        }

        // 落盘后再核对一次，防止替换到错误内容却不自知
        let installedPlist = target.appendingPathComponent("Contents/Info.plist")
        let installed = NSDictionary(contentsOfFile: installedPlist.path)?["CFBundleShortVersionString"] as? String
        guard installed == expectedVersion else {
            restoreBackup(backup, to: target, fm: fm)
            throw UpdateInstallError.versionMismatch(expected: expectedVersion,
                                                     actual: installed ?? "未知")
        }
    }

    private static func restoreBackup(_ backup: URL, to target: URL, fm: FileManager) {
        guard fm.fileExists(atPath: backup.path) else { return }
        if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
        try? fm.moveItem(at: backup, to: target)
    }

    /// 下次启动时清理上一次更新的回滚副本。只清自己生成的、且当前版本已确认的备份。
    static func cleanupBackupIfNeeded() {
        let fm = FileManager.default
        let backup = Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("Annona.previous.app")
        guard fm.fileExists(atPath: backup.path) else { return }
        guard let installed = AppDefaults.shared.object(forKey: "lastInstalledVersion") as? String,
              installed == AppInfo.version else { return }
        try? fm.removeItem(at: backup)
    }

    /// 用 `/usr/bin/open -n` 起新实例；只有启动成功，调用方才终止旧进程。
    @discardableResult
    static func relaunch(_ target: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", target.path]
        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }

    // MARK: 只读探针

    /// `--probe-update`：完整跑下载 + 哈希 + 解压 + 版本/签名校验，**不安装**。
    static func probe() async {
        do {
            let package = try await fetchLatest()
            print("最新版本：\(package.version)")
            print("发布页：\(package.pageURL.absoluteString)")
            print("资产：\(package.asset.name)")
            print("大小：\(package.asset.size.map(String.init) ?? "未知") 字节")
            print("digest：\(package.asset.digest ?? "无")")

            var lastBucket = -1
            let data = try await download(package.asset) { fraction in
                let bucket = Int(fraction * 10)
                if bucket > lastBucket {
                    lastBucket = bucket
                    print("下载：\(bucket * 10)%")
                }
            }
            print("sha256：通过（\(data.count) 字节）")

            let dir = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: dir) }
            let app = try extractAndValidate(data, version: package.version, in: dir)
            print("解包校验：通过（\(app.lastPathComponent)，版本 \(package.version)，签名有效）")
            print("结论：具备自动安装条件；探针未改动 \(Bundle.main.bundleURL.path)")
            exit(0)
        } catch let error as UpdateLookupError where error == .notPublished {
            print("探针失败：尚未发布正式版本")
            exit(1)
        } catch {
            print("探针失败：\(error.localizedDescription)")
            exit(1)
        }
    }

    /// `--probe-install`：在临时目录用真实 Release 包演练完整替换流程，
    /// 包括备份与落盘版本核对。不写入用户偏好、不重启、不碰 /Applications。
    static func probeInstall() async {
        let fm = FileManager.default
        do {
            let package = try await fetchLatest()
            let dir = try makeTempDirectory()
            defer { try? fm.removeItem(at: dir) }

            let target = dir.appendingPathComponent("Annona.app", isDirectory: true)
            let installed = URL(fileURLWithPath: "/Applications/Annona.app")
            if fm.fileExists(atPath: installed.path) {
                try fm.copyItem(at: installed, to: target)
            } else {
                let contents = target.appendingPathComponent("Contents", isDirectory: true)
                try fm.createDirectory(at: contents, withIntermediateDirectories: true)
                NSDictionary(dictionary: ["CFBundleShortVersionString": "0.0.0"])
                    .write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
            }
            let old = NSDictionary(contentsOfFile: target.appendingPathComponent("Contents/Info.plist").path)?[
                "CFBundleShortVersionString"
            ] as? String ?? "未知"

            let data = try await download(package.asset)
            let incomingDir = dir.appendingPathComponent("incoming", isDirectory: true)
            try fm.createDirectory(at: incomingDir, withIntermediateDirectories: true)
            let app = try extractAndValidate(data, version: package.version, in: incomingDir)
            try replace(app, target: target, expectedVersion: package.version)

            let now = NSDictionary(contentsOfFile: target.appendingPathComponent("Contents/Info.plist").path)?[
                "CFBundleShortVersionString"
            ] as? String ?? "未知"
            let backup = dir.appendingPathComponent("Annona.previous.app")
            let back = NSDictionary(contentsOfFile: backup.appendingPathComponent("Contents/Info.plist").path)?[
                "CFBundleShortVersionString"
            ] as? String ?? "无备份"

            print("演练目标：\(target.path)（临时目录）")
            print("替换前：\(old) → 替换后：\(now)")
            print("回滚副本：\(back)")
            guard now == package.version, back == old else {
                print("演练失败：落盘版本或备份不符")
                exit(1)
            }
            print("结论：下载校验 + 替换 + 备份均通过；未触碰 /Applications")
            exit(0)
        } catch {
            print("演练失败：\(error.localizedDescription)")
            exit(1)
        }
    }

    // MARK: 工具

    private static func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnnonaUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateInstallError.commandFailed(
                (executable as NSString).lastPathComponent,
                output.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return output
    }
}
