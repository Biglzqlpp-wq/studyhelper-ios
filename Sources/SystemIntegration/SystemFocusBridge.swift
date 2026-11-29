import Combine
import Foundation
#if FOCUS_STATUS_ENTITLED
import Intents
#endif

/// 系统专注模式（iOS Focus）联动。
///
/// `INFocusStatusCenter` 要求 `com.apple.developer.focus-status` entitlement，并且描述文件
/// 必须实际授予该能力。没有该权限的包不能只依赖 authorizationStatus 降级：部分系统版本
/// 会在访问默认中心时直接终止进程。因此仅在构建显式定义 `FOCUS_STATUS_ENTITLED` 时
/// 编译并调用 Focus API；其余安装包一律使用 App 内手动免打扰。
@MainActor
final class SystemFocusBridge: ObservableObject {
    static let shared = SystemFocusBridge()

    @Published private(set) var isSystemFocused = false
    @Published private(set) var statusText = "未开启"
    @Published private(set) var lastError: String?
    @Published private(set) var authorized = false

#if FOCUS_STATUS_ENTITLED
    private var requested = false
#endif

    private init() {}

    var followEnabled: Bool { SystemIntegrationSettings.followSystemFocus }

    func startIfNeeded() {
        guard followEnabled else {
            isSystemFocused = false
            statusText = "跟随系统专注已关闭"
            return
        }

#if FOCUS_STATUS_ENTITLED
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
#else
        authorized = false
        isSystemFocused = false
        lastError = nil
        statusText = "当前安装包未包含系统专注权限，已降级为手动免打扰"
#endif
    }

    func refresh() {
        guard followEnabled else {
            isSystemFocused = false
            statusText = "跟随系统专注已关闭"
            return
        }

#if FOCUS_STATUS_ENTITLED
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
#else
        authorized = false
        isSystemFocused = false
        statusText = "当前安装包未包含系统专注权限，已降级为手动免打扰"
#endif
    }

    /// 关闭跟随时立刻清掉系统状态，避免 App 内一直显示免打扰。
    func stopFollowing() {
#if FOCUS_STATUS_ENTITLED
        requested = false
#endif
        authorized = false
        isSystemFocused = false
        lastError = nil
        statusText = "跟随系统专注已关闭"
        SystemDND.setActive(false)
    }
}
