import CoreHaptics
import SwiftUI
import UIKit

// MARK: - Today OS 3.0 护眼与单手易用性全局配置

@MainActor
final class TodayOSAppearanceStore: ObservableObject {
    static let shared = TodayOSAppearanceStore()

    private enum Keys {
        static let oledManual = "todayos.ui.oled.manual.v1"
        static let oledAutoNight = "todayos.ui.oled.autoNight.v1"
        static let thumbDock = "todayos.ui.thumbDock.v1"
        static let shakeInbox = "todayos.ui.shakeInbox.v1"
    }

    @Published var oledManual: Bool {
        didSet { UserDefaults.standard.set(oledManual, forKey: Keys.oledManual) }
    }
    @Published var oledAutoNight: Bool {
        didSet { UserDefaults.standard.set(oledAutoNight, forKey: Keys.oledAutoNight) }
    }
    @Published var showThumbDock: Bool {
        didSet { UserDefaults.standard.set(showThumbDock, forKey: Keys.thumbDock) }
    }
    @Published var shakeToInboxEnabled: Bool {
        didSet { UserDefaults.standard.set(shakeToInboxEnabled, forKey: Keys.shakeInbox) }
    }

    private init() {
        let d = UserDefaults.standard
        oledManual = d.bool(forKey: Keys.oledManual)
        oledAutoNight = d.object(forKey: Keys.oledAutoNight) == nil ? true : d.bool(forKey: Keys.oledAutoNight)
        showThumbDock = d.object(forKey: Keys.thumbDock) == nil ? false : d.bool(forKey: Keys.thumbDock)
        shakeToInboxEnabled = d.object(forKey: Keys.shakeInbox) == nil ? true : d.bool(forKey: Keys.shakeInbox)
    }

    /// 当前是否处于深夜 OLED 纯黑低蓝光护眼态（22:00 - 06:00 或用户手动开启）。
    var isOLEDNightActive: Bool {
        if oledManual { return true }
        guard oledAutoNight else { return false }
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= 22 || hour < 6
    }
}

// MARK: - 明确流程步骤条（让每条多步闭环一眼看清当前进度）

struct FlowStepHeader: View {
    let steps: [String]
    let currentIndex: Int
    var accent: Color = DS.Palette.accent
    var onSelect: ((Int) -> Void)? = nil

    var body: some View {
        DSCard(padding: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, title in
                    let done = idx < currentIndex
                    let active = idx == currentIndex
                    Button {
                        if let onSelect {
                            DSHaptics.tap()
                            onSelect(idx)
                        }
                    } label: {
                        VStack(spacing: DS.Spacing.xs) {
                            HStack(spacing: DS.Spacing.xs) {
                                ZStack {
                                    Circle()
                                        .fill(done ? DS.Palette.success : (active ? accent : DS.Palette.card3))
                                        .frame(width: 18, height: 18)
                                    if done {
                                        Image(systemName: "checkmark")
                                            .font(DS.Typography.micro.weight(.bold))
                                            .foregroundStyle(Color.black)
                                    } else {
                                        Text("\(idx + 1)")
                                            .font(DS.Typography.micro.monospaced().weight(.bold))
                                            .foregroundStyle(active ? Color.white : DS.Palette.text3)
                                    }
                                }
                                if idx < steps.count - 1 {
                                    Rectangle()
                                        .fill(done ? DS.Palette.success.opacity(0.6) : DS.Palette.separator)
                                        .frame(height: 1.5)
                                }
                            }
                            Text(title)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? DS.Palette.text1 : (done ? DS.Palette.success : DS.Palette.text3))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(onSelect == nil)
                }
            }
        }
    }
}

// MARK: - 底部单手拇指主操作栏（高度 >= 48pt，减少够顶部的疲劳）

struct StickyBottomActionBar: View {
    @Environment(\.colorScheme) private var scheme
    let primaryTitle: String
    var primaryIcon: String? = nil
    var primaryDisabled: Bool = false
    var primaryBusy: Bool = false
    let primaryAction: () -> Void

    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: DS.Spacing.control) {
            if let secondaryTitle, let secondaryAction {
                Button {
                    DSHaptics.tap()
                    secondaryAction()
                } label: {
                    Text(secondaryTitle)
                        .font(DS.Typography.bodyStrong)
                        .frame(minHeight: 48)
                        .padding(.horizontal, DS.Layout.gutter)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            Button {
                DSHaptics.tap()
                primaryAction()
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    if primaryBusy {
                        ProgressView().tint(.white).controlSize(.small)
                    } else if let primaryIcon {
                        Image(systemName: primaryIcon)
                            .font(DS.Typography.caption.weight(.semibold))
                    }
                    Text(primaryTitle)
                        .font(DS.Typography.bodyStrong)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(primaryDisabled || primaryBusy)
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.control)
        .background(
            (scheme == .dark && TodayOSAppearanceStore.shared.isOLEDNightActive ? Color.black : DS.Palette.card)
                .opacity(0.96)
        )
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.hairline).frame(height: 1)
        }
    }
}

// MARK: - 全局悬浮轻提示 + 5 秒可撤销安全网

@MainActor
final class GlobalToastCenter: ObservableObject {
    static let shared = GlobalToastCenter()

    struct Banner: Identifiable {
        let id = UUID()
        let message: String
        let isError: Bool
        let undoTitle: String?
        let undoAction: (() -> Void)?
    }

    @Published private(set) var current: Banner?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(_ message: String,
              isError: Bool = false,
              undoTitle: String? = nil,
              duration: Double = 4.8,
              undo: (() -> Void)? = nil) {
        dismissTask?.cancel()
        current = Banner(message: message, isError: isError, undoTitle: undoTitle, undoAction: undo)
        if isError {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func triggerUndo() {
        guard let act = current?.undoAction else { return }
        dismissTask?.cancel()
        current = nil
        DSHaptics.tap()
        act()
    }

    func dismiss() {
        dismissTask?.cancel()
        current = nil
    }
}

struct GlobalToastOverlay: View {
    @ObservedObject private var center = GlobalToastCenter.shared

    var body: some View {
        VStack {
            Spacer()
            if let banner = center.current {
                HStack(spacing: DS.Spacing.control) {
                    Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(DS.Typography.body.weight(.semibold))
                        .foregroundStyle(banner.isError ? DS.Palette.warning : DS.Palette.success)
                    Text(banner.message)
                        .font(DS.Typography.caption.weight(.medium))
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let undoTitle = banner.undoTitle, banner.undoAction != nil {
                        Button(undoTitle) {
                            center.triggerUndo()
                        }
                        .font(DS.Typography.small.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(.horizontal, DS.Spacing.control)
                        .padding(.vertical, DS.Spacing.tight)
                        .background(DS.Palette.brass.opacity(0.14))
                        .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.5), lineWidth: 1))
                    }
                    Button {
                        center.dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(DS.Palette.text3)
                            .padding(DS.Spacing.xs)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.vertical, DS.Spacing.control)
                .background(DS.Palette.raised.opacity(0.97))
                .overlay(Rectangle().stroke(banner.isError ? DS.Palette.warning.opacity(0.6) : DS.Palette.hairline, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.45), radius: 12, y: 4)
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.bottom, 74)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: center.current?.id)
        .allowsHitTesting(center.current != nil)
    }
}

// MARK: - CoreHaptics 线性马达引擎（4-6 呼吸减压 / 考场双震 / 猫呼噜触觉）

@MainActor
final class TodayOSHapticsEngine {
    static let shared = TodayOSHapticsEngine()

    private var engine: CHHapticEngine?

    private init() {
        prepareEngineIfSupported()
    }

    private func prepareEngineIfSupported() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            engine = try? CHHapticEngine()
            engine?.isAutoShutdownEnabled = true
        }
        try? engine?.start()
    }

    /// 纸笔考场分段静默双震（不出声不扰民，清晰提醒切大题）。
    func playExamSectionDoublePulse() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            let g = UIImpactFeedbackGenerator(style: .medium)
            g.impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { g.impactOccurred() }
            return
        }
        prepareEngineIfSupported()
        let e1 = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.45)
            ],
            relativeTime: 0
        )
        let e2 = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.95),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55)
            ],
            relativeTime: 0.22
        )
        if let pattern = try? CHHapticPattern(events: [e1, e2], parameters: []),
           let player = try? engine?.makePlayer(with: pattern) {
            try? player.start(atTime: 0)
        }
    }

    /// 摸星轨大猫时的细腻“咕噜咕噜”呼噜震感（专注/扣桌期间由调用方屏蔽）。
    func playCatPurr(duration: TimeInterval = 0.72) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
            return
        }
        prepareEngineIfSupported()
        var events: [CHHapticEvent] = []
        let step: TimeInterval = 0.06
        var t: TimeInterval = 0
        var idx = 0
        while t < duration {
            let wave: Float = (idx % 2 == 0) ? 0.38 : 0.22
            events.append(CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: wave),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.14)
                ],
                relativeTime: t,
                duration: step * 0.85
            ))
            t += step
            idx += 1
        }
        if let pattern = try? CHHapticPattern(events: events, parameters: []),
           let player = try? engine?.makePlayer(with: pattern) {
            try? player.start(atTime: 0)
        }
    }

    /// 闭眼 4-6 呼吸减压的单段渐变触觉（inhale = true 渐强，false 渐弱）。
    func playBreathWave(inhale: Bool, duration: TimeInterval) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: inhale ? 0.7 : 0.35)
            return
        }
        prepareEngineIfSupported()
        let base = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.5),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12)
            ],
            relativeTime: 0,
            duration: duration
        )
        let points: [CHHapticParameterCurve.ControlPoint] = inhale
            ? [.init(relativeTime: 0, value: 0.10), .init(relativeTime: duration * 0.85, value: 0.72), .init(relativeTime: duration, value: 0.55)]
            : [.init(relativeTime: 0, value: 0.65), .init(relativeTime: duration * 0.7, value: 0.22), .init(relativeTime: duration, value: 0.05)]
        let curve = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: points,
            relativeTime: 0
        )
        if let pattern = try? CHHapticPattern(events: [base], parameterCurves: [curve]),
           let player = try? engine?.makePlayer(with: pattern) {
            try? player.start(atTime: 0)
        }
    }
}
