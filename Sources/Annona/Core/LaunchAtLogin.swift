import Foundation
import ServiceManagement

/// 开机自动启动。
///
/// 用 `SMAppService.mainApp`（macOS 13+），而不是老式的 `LoginItems` AppleScript：
/// 后者会弹「想控制系统事件」的授权框，而且用户很难在设置里找到并关掉。
///
/// 本 App 是 ad-hoc 签名 + LSUIElement，SMAppService 可以直接注册，
/// 但 macOS 15 上仍可能返回 `.requiresApproval`——此时需要用户去
/// 系统设置 → 通用 → 登录项与扩展 里手动批准，界面会给出提示。
@MainActor
final class LaunchAtLogin: ObservableObject {

    static let shared = LaunchAtLogin()

    @Published private(set) var isEnabled = false
    @Published private(set) var message: String?

    private let service = SMAppService.mainApp

    init() {
        refresh()
    }

    func refresh() {
        switch service.status {
        case .enabled:
            isEnabled = true
            message = nil
        case .requiresApproval:
            isEnabled = false
            message = "需在系统设置 → 通用 → 登录项与扩展中批准"
        default:
            isEnabled = false
            // 只在确实需要提示时才留 message；初次读取（未注册）不是错误
            if message?.hasPrefix("设置失败") == true { message = nil }
        }
    }

    func set(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            // 先按用户意图更新 UI；系统状态稍后再校准
            isEnabled = enabled
            message = nil
        } catch {
            isEnabled = false
            message = "设置失败：\(error.localizedDescription)"
            return
        }

        // 注册后系统可能返回 requiresApproval，延迟读一次真实状态
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            refresh()
        }
    }
}
