import XCTest
@testable import Annona

/// 更新安装链路的契约测试。
///
/// 不联网、不碰 /Applications：只测「选哪个资产」「digest 怎么解析」
/// 「替换与回滚是否真按预期落盘」。真实的下载/哈希/签名校验由 `--probe-update` 验证。
final class UpdateInstallerTests: XCTestCase {

    private var temp: URL!

    override func setUp() {
        super.setUp()
        temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnnonaUpdateTests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: temp)
        super.tearDown()
    }

    private func asset(name: String,
                       digest: String? = "sha256:" + String(repeating: "a", count: 64),
                       url: String = "https://example.com/a.zip") -> ReleaseAsset {
        ReleaseAsset(name: name, size: 100, digest: digest, browser_download_url: url)
    }

    /// 造一个只有 Info.plist 的假 .app，足够验证版本核对与目录替换
    @discardableResult
    private func makeApp(in dir: URL, named name: String = "Annona.app", version: String) throws -> URL {
        let app = dir.appendingPathComponent(name, isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = contents.appendingPathComponent("Info.plist")
        let info: [String: Any] = [
            "CFBundleShortVersionString": version,
            "CFBundleIdentifier": "com.shaun.annona"
        ]
        XCTAssertTrue(NSDictionary(dictionary: info).write(to: plist, atomically: true))
        return app
    }

    private func version(of app: URL) -> String? {
        NSDictionary(contentsOfFile: app.appendingPathComponent("Contents/Info.plist").path)?[
            "CFBundleShortVersionString"
        ] as? String
    }

    // MARK: 资产选择

    func testSelectAssetPrefersAnnonaZip() {
        let assets = [
            asset(name: "Annona-0.2.0.dmg"),
            asset(name: "Annona-0.2.0.zip"),
            asset(name: "Other.zip")
        ]
        XCTAssertEqual(UpdateInstaller.selectAsset(assets)?.name, "Annona-0.2.0.zip")
    }

    func testSelectAssetFallsBackToAnyZip() {
        let assets = [asset(name: "release.zip"), asset(name: "Annona.dmg")]
        XCTAssertEqual(UpdateInstaller.selectAsset(assets)?.name, "release.zip")
    }

    func testSelectAssetReturnsNilWhenOnlyDmg() {
        XCTAssertNil(UpdateInstaller.selectAsset([asset(name: "Annona-0.2.0.dmg")]),
                     "没有 zip 时就明确失败，不要把 dmg 当 zip 解")
    }

    // MARK: digest 解析

    func testSha256HexParsing() {
        let hex = String(repeating: "3c", count: 32)
        XCTAssertEqual(UpdateInstaller.sha256Hex("sha256:\(hex)"), hex)
        XCTAssertEqual(UpdateInstaller.sha256Hex("SHA256:\(hex)"), hex, "前缀大小写不敏感")
        XCTAssertNil(UpdateInstaller.sha256Hex("md5:\(hex)"))
        XCTAssertNil(UpdateInstaller.sha256Hex("sha256:abcd"), "长度不足不能当作校验通过")
        XCTAssertNil(UpdateInstaller.sha256Hex(nil))
        let nonHex = String(repeating: "g", count: 64)
        XCTAssertNil(UpdateInstaller.sha256Hex("sha256:\(nonHex)"))
    }

    // MARK: 替换与回滚

    func testReplaceCreatesBackupAndInstallsNewVersion() throws {
        let target = try makeApp(in: temp, version: "0.1.0")
        let incomingDir = temp.appendingPathComponent("incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incomingDir, withIntermediateDirectories: true)
        let incoming = try makeApp(in: incomingDir, version: "0.2.0")

        try UpdateInstaller.replace(incoming, target: target, expectedVersion: "0.2.0")

        XCTAssertEqual(version(of: target), "0.2.0")
        let backup = temp.appendingPathComponent("Annona.previous.app")
        XCTAssertEqual(version(of: backup), "0.1.0", "旧版本必须留在同目录供回滚")
    }

    func testReplaceRollsBackWhenInstalledVersionWrong() throws {
        let target = try makeApp(in: temp, version: "0.1.0")
        let incomingDir = temp.appendingPathComponent("incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incomingDir, withIntermediateDirectories: true)
        let incoming = try makeApp(in: incomingDir, version: "9.9.9")

        XCTAssertThrowsError(
            try UpdateInstaller.replace(incoming, target: target, expectedVersion: "0.2.0")
        ) { error in
            guard case UpdateInstallError.versionMismatch = error else {
                return XCTFail("应报版本不符，实际：\(error)")
            }
        }
        XCTAssertEqual(version(of: target), "0.1.0", "校验失败要把旧版还原，不能留一个错版本")
    }

    func testReplaceRejectsNonAppTarget() throws {
        let dir = temp.appendingPathComponent("not-an-app", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let incoming = try makeApp(in: temp, named: "incoming.app", version: "0.2.0")

        XCTAssertThrowsError(try UpdateInstaller.replace(incoming, target: dir, expectedVersion: "0.2.0"))
    }
}
