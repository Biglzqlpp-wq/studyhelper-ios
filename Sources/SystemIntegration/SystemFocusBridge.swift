import Combine
import Foundation
import Intents

/// 系统专注模式（iOS Focus）联动。
///
/// 依赖：`com.apple.developer.focus-status` entitlement。
/// 免费自签通常拿不到这个能力，授权会停留在未授权；此时全部功能自动降级为
/// App 内手动免打扰，并在设置页明确提示，不影响计时、锁屏卡和小组件。
@MainActor
final class SystemFocusBridge: ObservableObject {
    static let shared = SystemFocusBridge()

    @Published private(set) var isSystemFocused = false
    @Published private(set) var statusText = "未开启"
    @Published private(set) var lastError: String?
    @Published private(set) var authorized = false

    private var requested = false

    private init() {}

    var followEnabled: Bool { SystemIntegrationSettings.followSystemFocus }

    func startIfNeeded() {
        guard followEnabled else {
            isSystemFocused = false
            statusText = "跟随系统专注已关闭"
            return
        }
        guard #available(iOS 15.0, *) else {
            statusText = "当前系统版本不支持专注状态读取"
            return
        }

        let center = INFocusStatusCenter.default
        switch center.authorizationStatus {
        case .authorized:
            authorized = true
            lastError = nil
            refresh()
        case .denied:
            authorized = false
            statusText = "专注状态权限被拒绝，已降级为手动免打扰"
        case .restricted:
            authorized = false
            statusText = "系统限制了专注状态读取，已降级为手动免打扰"
        case .notDetermined:
            guard !requested else { return }
            requested = true
            center.requestAuthorization { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    self.authorized = status == .authorized
                    if status == .authorized {
                        self.lastError = nil
                        self.refresh()
                    } else {
                        self.statusText = "未获得专注状态权限，已降级为手动免打扰"
                    }
                }
            }
        @unknown default:
            authorized = false
            statusText = "专注状态授权状态未知，已降级为手动免打扰"
        }
    }

    func refresh() {
        guard followEnabled else {
            isSystemFocused = false
            statusText = "跟随系统专注已关闭"
            return
        }
        guard #available(iOS 15.0, *) else { return }
        let center = INFocusStatusCenter.default
        guard center.authorizationStatus == .authorized else {
            authorized = false
            isSystemFocused = false
            return
        }
        authorized = true
        let focused = center.focusStatus.isFocused ?? false
        isSystemFocused = focused
        statusText = focused ? "系统专注中" : "系统未在专注"
    }

    /// 关闭跟随时立刻清掉系统状态，避免 App 内一直显示免打扰。
    func stopFollowing() {
        requested = false
        authorized = false
        isSystemFocused = false
        lastError = nil
        statusText = "跟随系统专注已关闭"
        SystemDND.setActive(false)
    }
}