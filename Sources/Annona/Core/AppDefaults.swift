import Foundation

/// UserDefaults 统一入口。
///
/// 需要显式 suite 的唯一原因是 **CLI**：用裸二进制跑 `--dump-label` / `--probe` 时，
/// `UserDefaults.standard` 会落到以进程名命名的域，读不到用户设置
/// （曾导致命令行验证一直用默认省「上海」，与界面不符）。
///
/// 但反过来，在 .app 内运行时 `standard` 本来就是本 App 的域，
/// 再用 `UserDefaults(suiteName: bundleID)` 会触发系统警告：
/// 「Using your own bundle identifier as an NSUserDefaults suite name does not make sense」。
///
/// 所以按运行形态选择：.app 内用 `.standard`，裸二进制用显式 suite。
/// 两者指向同一个 plist（`~/Library/Preferences/com.shaun.annona.plist`），数据互通。
enum AppDefaults {

    static let bundleID = "com.shaun.annona"

    static let shared: UserDefaults = {
        if Bundle.main.bundleIdentifier == bundleID {
            return .standard
        }
        return UserDefaults(suiteName: bundleID) ?? .standard
    }()
}
