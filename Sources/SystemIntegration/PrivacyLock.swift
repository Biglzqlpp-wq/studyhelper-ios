import Foundation
import LocalAuthentication
import SwiftUI

/// App 隐私锁：Face ID / 设备密码保护成绩、问卷与私人笔记。
/// 只使用 LocalAuthentication，不需要额外 entitlement；需在 Info.plist 提供 NSFaceIDUsageDescription。
@MainActor
final class PrivacyLockManager: ObservableObject {
    static let shared = PrivacyLockManager()

    @Published private(set) var isUnlocked = false
    @Published private(set) var shieldVisible = false
    @Published private(set) var lastError: String?

    private var backgroundedAt: Date?
    private var wasUnlockedBeforeBackground = false

    private init() {
        if SystemIntegrationSettings.privacyEnabled {
            isUnlocked = false
        } else {
            isUnlocked = true
        }
    }

    var enabled: Bool { SystemIntegrationSettings.privacyEnabled }

    func setEnabled(_ value: Bool) {
        SystemIntegrationSettings.privacyEnabled = value
        if value {
            isUnlocked = false
        } else {
            isUnlocked = true
            shieldVisible = false
        }
    }

    /// 进入后台：立刻盖上遮罩，避免 App 切换器里露出成绩/笔记。
    func appDidEnterBackground() {
        backgroundedAt = Date()
        wasUnlockedBeforeBackground = isUnlocked
        shieldVisible = enabled
        if enabled {
            isUnlocked = false
        }
    }

    func appWillEnterForeground() {
        shieldVisible = false
        guard enabled else { return }
        let grace = TimeInterval(SystemIntegrationSettings.privacyGraceSeconds)
        if let backgroundedAt, Date().timeIntervalSince(backgroundedAt) <= grace {
            // 短暂切出（例如授权弹窗）不重复要求 Face ID。
            isUnlocked = wasUnlockedBeforeBackground
            return
        }
        isUnlocked = false
    }

    @discardableResult
    func unlock() async -> Bool {
        guard enabled else {
            isUnlocked = true
            return true
        }
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = "用设备密码"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastError = error?.localizedDescription ?? "这台设备还没有设置 Face ID 或设备密码。"
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                      localizedReason: "验证身份后查看成绩、问卷与私人笔记")
            isUnlocked = ok
            lastError = ok ? nil : "验证未通过。"
            return ok
        } catch {
            lastError = error.localizedDescription
            isUnlocked = false
            return false
        }
    }
}

/// 敏感页面的统一门禁。未开启隐私锁时完全透明，不影响原页面。
struct PrivacyGate<Content: View>: View {
    @StateObject private var lock = PrivacyLockManager.shared
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            if !lock.enabled || lock.isUnlocked {
                content
            } else {
                PrivacyUnlockView()
                    .environmentObject(lock)
            }
        }
    }
}

struct PrivacyUnlockView: View {
    @EnvironmentObject private var lock: PrivacyLockManager
    @State private var busy = false

    var body: some View {
        LSWrapped {
            VStack(spacing: DS.Layout.gutter) {
                Image(systemName: "faceid")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(DS.Palette.accent)
                Text("这块内容已上锁")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text("成绩、问卷与私人笔记只在 Face ID / 设备密码验证后显示。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 26)

                Button {
                    Task {
                        busy = true
                        _ = await lock.unlock()
                        busy = false
                    }
                } label: {
                    HStack(spacing: DS.Spacing.tight) {
                        if busy { ProgressView().tint(.white) }
                        Text(busy ? "验证中…" : "解锁")
                    }
                    .frame(maxWidth: 220)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(busy)

                if let error = lock.lastError {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DS.Layout.section)
                }
            }
        }
        .task {
            // 进入敏感页就主动弹一次系统验证；失败仍可手动点解锁。
            if !lock.isUnlocked, !busy {
                busy = true
                _ = await lock.unlock()
                busy = false
            }
        }
    }
}

/// App 切换器遮罩：不显示任何学习内容。
struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            DS.Palette.canvas.ignoresSafeArea()
            VStack(spacing: DS.Spacing.md) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(DS.Palette.accent)
                Text("学习助手已锁定")
                    .font(DS.Typography.body.weight(.semibold))
                    .foregroundStyle(DS.Palette.text2)
                Text("回到 App 后用 Face ID 继续")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }
}