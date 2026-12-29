import CoreMotion
import SwiftUI
import UIKit

// MARK: - #1 零权限「扣桌即学」纸笔专注模式（距离传感器 + 重力朝下，绝不依赖 Family Controls）

@MainActor
final class FaceDownSensorEngine: ObservableObject {
    @Published private(set) var isFaceDown: Bool = false
    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var liftWarningSeconds: Int = 0
    @Published var allowStandMode: Bool = false

    private let motionManager = CMMotionManager()
    private var tickTimer: Timer?
    private var proximityObserver: NSObjectProtocol?
    private var proximityNear = false
    private var accelFaceDown = false
    private var activeSessionRunning = false

    func startMonitoring(targetMinutes: Int, subject: String) {
        stopMonitoring()
        isMonitoring = true
        elapsedSeconds = 0
        liftWarningSeconds = 0
        activeSessionRunning = true

        // 1. 距离传感器（0 权限）
        UIDevice.current.isProximityMonitoringEnabled = true
        proximityObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.proximityStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.proximityNear = UIDevice.current.proximityState
                self.evaluateFaceDown()
            }
        }

        // 2. 加速度计 Z 轴朝下判定（0 隐私弹窗）
        if motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = 0.5
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let z = data?.acceleration.z else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.accelFaceDown = (z > 0.72)
                    self.evaluateFaceDown()
                }
            }
        }

        // 启动灵动岛与桌宠专注静音
        if !FocusSessionEngine.shared.hasSession {
            FocusSessionEngine.shared.start(
                title: "\(subject) · 扣桌专注",
                subject: subject,
                minutes: targetMinutes,
                taskID: nil
            )
        }
        GeminiPetStore.shared.setFocusSilence(true)

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionRunning else { return }
                if self.isFaceDown || self.allowStandMode {
                    self.elapsedSeconds += 1
                    self.liftWarningSeconds = 0
                } else if self.elapsedSeconds > 0 {
                    self.liftWarningSeconds += 1
                }
            }
        }
    }

    func stopMonitoring() {
        activeSessionRunning = false
        isMonitoring = false
        tickTimer?.invalidate()
        tickTimer = nil
        motionManager.stopAccelerometerUpdates()
        UIDevice.current.isProximityMonitoringEnabled = false
        if let obs = proximityObserver {
            NotificationCenter.default.removeObserver(obs)
            proximityObserver = nil
        }
        GeminiPetStore.shared.setFocusSilence(false)
    }

    private func evaluateFaceDown() {
        let nowFaceDown = accelFaceDown || (proximityNear && UIDevice.current.orientation == .faceDown)
        if nowFaceDown != isFaceDown {
            isFaceDown = nowFaceDown
            if nowFaceDown {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
        }
    }
}

struct FaceDownFocusSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @StateObject private var sensor = FaceDownSensorEngine()

    @State private var targetMinutes: Int = 25
    @State private var subject: String = "数学"

    private let presets = [5, 15, 25, 45]
    private let subjects = ["数学", "物理", "化学", "语文", "英语", "自习"]

    var body: some View {
        NavigationStack {
            LSPage(no: "FLIP", en: "FACE DOWN", title: "扣桌即学专注",
                   subtitle: "把手机屏幕朝下扣在课桌上自动开始纸笔计时、桌宠静音；不强锁屏、不扣分。",
                   sideTop: "\(targetMinutes)M", sideBottom: sensor.isFaceDown ? "ACTIVE" : "READY", back: false) {

                DSCard(padding: DS.Layout.gutter) {
                    VStack(spacing: DS.Spacing.md) {
                        Image(systemName: sensor.isFaceDown || sensor.allowStandMode ? "moon.stars.fill" : "iphone.gen3.radiowaves.left.and.right")
                            .font(.system(size: 38))
                            .foregroundStyle(sensor.isFaceDown || sensor.allowStandMode ? DS.Palette.success : DS.Palette.brass)

                        Text(formattedTime)
                            .font(.system(size: 46, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)

                        Text(statusMessage)
                            .font(DS.Typography.body)
                            .foregroundStyle(sensor.liftWarningSeconds >= 5 ? DS.Palette.warning : DS.Palette.text2)
                            .multilineTextAlignment(.center)

                        if sensor.liftWarningSeconds >= 5 && !sensor.allowStandMode {
                            Button {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.activeSheet = .quickInbox
                            } label: {
                                Label("有突发想法？先 1 秒扔进闪电收件箱再扣回去", systemImage: "bolt.fill")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                if !sensor.isMonitoring {
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.control) {
                            LSCardHeader(kicker: "SETUP · 选择时长与科目", tag: "\(targetMinutes) MIN")
                            HStack(spacing: DS.Spacing.sm) {
                                ForEach(presets, id: \.self) { m in
                                    Button("\(m) 分钟") {
                                        DSHaptics.tap()
                                        targetMinutes = m
                                    }
                                    .font(DS.Typography.caption.weight(targetMinutes == m ? .bold : .medium))
                                    .foregroundStyle(targetMinutes == m ? Color.black : DS.Palette.text2)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(targetMinutes == m ? DS.Palette.brass : DS.Palette.card3)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            }
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.tight) {
                                    ForEach(subjects, id: \.self) { s in
                                        Button(s) {
                                            DSHaptics.tap()
                                            subject = s
                                        }
                                        .font(DS.Typography.caption.weight(subject == s ? .bold : .medium))
                                        .foregroundStyle(subject == s ? Color.white : DS.Palette.text2)
                                        .padding(.horizontal, DS.Spacing.md)
                                        .padding(.vertical, DS.Spacing.tight)
                                        .background(subject == s ? DS.Palette.accent : DS.Palette.card3)
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    }
                                }
                            }
                        }
                    }
                }

                Toggle(isOn: $sensor.allowStandMode) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("桌面支架模式（不扣桌也正常计时）")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("把手机立在支架上看计时或搭配灵动岛时开启。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
                .tint(DS.Palette.success)
                .padding(DS.Spacing.md)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: sensor.isMonitoring ? "结束并结算本次专注" : "开始扣桌专注（桌宠自动静音）",
                    primaryIcon: sensor.isMonitoring ? "checkmark.circle.fill" : "play.fill",
                    primaryAction: {
                        if sensor.isMonitoring {
                            finishSession()
                        } else {
                            sensor.startMonitoring(targetMinutes: targetMinutes, subject: subject)
                        }
                    },
                    secondaryTitle: "关闭",
                    secondaryAction: {
                        sensor.stopMonitoring()
                        dismiss()
                    }
                )
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            sensor.stopMonitoring()
        }
    }

    private var formattedTime: String {
        let m = sensor.elapsedSeconds / 60
        let s = sensor.elapsedSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    private var statusMessage: String {
        if !sensor.isMonitoring {
            return "点底部按钮后，把手机屏幕朝下扣在课桌上即自动开始计时。"
        }
        if sensor.allowStandMode {
            return "桌面支架计时中 · 桌宠已自动静音，安心做题。"
        }
        if sensor.isFaceDown {
            return "已检测到扣桌 · 专注计时运行中"
        }
        if sensor.liftWarningSeconds >= 5 {
            return "手机已翻起 \(sensor.liftWarningSeconds) 秒（计时自动暂停），随时扣回继续"
        }
        return "等待将手机屏幕朝下扣在桌面上…"
    }

    private func finishSession() {
        let mins = max(1, sensor.elapsedSeconds / 60)
        sensor.stopMonitoring()
        if FocusSessionEngine.shared.hasSession {
            FocusSessionEngine.shared.finish(store: store, completed: true, reason: "扣桌专注完成")
        }
        GeminiPetStore.shared.notifyLearningEvent(kind: "focus_done", detail: "完成 \(mins) 分钟\(subject)扣桌专注")
        GlobalToastCenter.shared.show("已结算 \(mins) 分钟\(subject)纸笔专注")
        dismiss()
    }
}
