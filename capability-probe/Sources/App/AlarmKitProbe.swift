import SwiftUI

#if canImport(AlarmKit)
import AlarmKit
#endif

@MainActor
final class AlarmKitProbe: ObservableObject {
    @Published var frameworkLinked: Bool = Self.isFrameworkLinked
    @Published var osSupported: Bool = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    )
    @Published var status: String = "未检测"
    @Published var errorText: String?

    private static var isFrameworkLinked: Bool {
        #if canImport(AlarmKit)
        return true
        #else
        return false
        #endif
    }

    func check() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized:
                status = "已授权"
            case .denied:
                status = "已被拒绝"
            case .notDetermined:
                status = "未决定（需请求授权）"
            @unknown default:
                status = "未知状态"
            }
        } else {
            status = "系统低于 iOS 26"
        }
        #else
        status = "AlarmKit 未链接"
        #endif
    }

    func requestAuthorization() {
        errorText = nil
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task {
                do {
                    let state = try await AlarmManager.shared.requestAuthorization()
                    self.status = "请求结果：\(state)"
                } catch {
                    self.errorText = String(describing: error)
                    self.status = "请求失败"
                }
            }
        } else {
            status = "系统低于 iOS 26"
        }
        #else
        status = "AlarmKit 未链接"
        #endif
    }
}
