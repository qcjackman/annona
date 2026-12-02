import Foundation
import UserNotifications

/// 调价日本地通知。
///
/// 产品里最有价值的时机就是「调价日 24:00 价格生效」——这是技术方案 W5 承诺、
/// 但此前一直没实现的能力。菜单栏工具用户不会一直盯着，只有主动提醒才能把这个时机送到。
///
/// 触发规则：
/// - 用户在设置里显式开启（默认关闭），开启时才请求通知授权；
/// - 每次刷新调价日历后检查：若「今天」是最近一次已公布调价日，且今天还没提醒过，发一条通知；
/// - 用 UserDefaults 记录上次提醒的调价日期，保证同一轮只提醒一次。
@MainActor
final class NotificationManager: ObservableObject {

    static let shared = NotificationManager()

    private let defaults = AppDefaults.shared
    private let enabledKey = "fuelChangeNotification"
    private let lastNotifiedKey = "lastNotifiedAdjustDate"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: enabledKey)
            if isEnabled { requestAuthorization() }
        }
    }

    /// 授权状态，供设置页提示「需在系统设置里允许通知」
    @Published private(set) var authorizationGranted = false

    private init() {
        isEnabled = defaults.bool(forKey: enabledKey)
    }

    // MARK: - 授权

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationGranted = settings.authorizationStatus == .authorized
    }

    /// 彩票中奖提醒由彩票模块自己的开关驱动，这里只负责授权。
    func requestAuthorizationIfNeeded() {
        requestAuthorization()
    }

    private func requestAuthorization() {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .notDetermined:
                let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
                authorizationGranted = granted
            case .authorized:
                authorizationGranted = true
            default:
                authorizationGranted = false
            }
        }
    }

    // MARK: - 提醒

    /// 检查并可能发出调价提醒。由 AppState 在刷新完调价日历后调用。
    /// - Parameter entries: 调价日历条目
    /// - Parameter now: 当前时间（注入便于测试）
    func checkAndNotify(entries: [FuelCalendar.Entry], now: Date = .now) async {
        guard isEnabled, authorizationGranted else { return }

        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: now)

        // 最近一次「已公布」的调价日
        guard let lastPublished = entries
            .filter({ !$0.isPending && cal.startOfDay(for: $0.date) <= today })
            .map({ cal.startOfDay(for: $0.date) })
            .max() else { return }

        // 只在调价日当天提醒；非调价日不打扰
        guard lastPublished == today else { return }

        // 同一轮只提醒一次：用调价日期做去重键
        let key = Self.dateKey(lastPublished)
        guard defaults.string(forKey: lastNotifiedKey) != key else { return }

        let content = UNMutableNotificationContent()
        content.title = "今日油价调整"
        content.body = "新一轮成品油调价已生效，点开查看最新价格。"
        content.sound = .default

        // 立即触发（1 秒后，给通知中心一点注册时间）
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "com.shaun.annona.fuelchange.\(key)",
            content: content,
            trigger: trigger
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
            defaults.set(key, forKey: lastNotifiedKey)
        } catch {
            // 通知失败不应影响数据刷新，静默即可
        }
    }

    /// 开奖比对后出现中奖时发一条通知。同一期同一彩种用固定 identifier，
    /// 即使重复刷新也不会堆积多条。
    func notifyLotteryWin(game: LotteryGame, issue: String, count: Int) async {
        guard authorizationGranted else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(game.displayName) 中奖提醒"
        content.body = "第 \(issue) 期比对到 \(count) 注中奖，点开查看明细。"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "com.shaun.annona.lottery.\(game.rawValue).\(issue)",
            content: content,
            trigger: trigger
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    private static func dateKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return f.string(from: date)
    }
}
