import SwiftUI

/// #23 闭眼握机 CoreHaptics 4-6 呼吸减压页（吸气 4 秒渐强震动 → 呼气 6 秒渐弱震动，0 权限）。
/// 模考失利、烦躁或切入低精力档时 60 秒稳住节奏，结束后一键衔接 5 分钟轻量重启。
struct BreathCalmSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let totalCycles = 6
    private let inhaleSeconds = 4
    private let exhaleSeconds = 6

    @State private var running = false
    @State private var cycle = 0
    @State private var isInhale = true
    @State private var phaseRemaining = 4
    @State private var circleScale: CGFloat = 0.62
    @State private var completed = false
    @State private var loopTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 26) {
                    VStack(spacing: DS.Spacing.tight) {
                        Text("CALM BREATH · 4-6 触觉呼吸引导")
                            .font(DS.Typography.label)
                            .tracking(1.6)
                            .foregroundStyle(DS.Palette.success)
                        Text(completed ? "状态已回稳，随时可以轻启 5 分钟" : (running ? "闭上眼睛，握住手机跟随手心震动" : "吸气 4 秒（渐强） · 呼气 6 秒（渐弱）"))
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, DS.Spacing.airy)

                    Spacer()

                    ZStack {
                        Circle()
                            .stroke(DS.Palette.success.opacity(0.22), lineWidth: 2)
                            .frame(width: 240, height: 240)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        (isInhale ? DS.Palette.success : DS.Palette.brass).opacity(0.45),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: 120
                                )
                            )
                            .frame(width: 220, height: 220)
                            .scaleEffect(circleScale)

                        VStack(spacing: DS.Spacing.tight) {
                            Text(completed ? "完成" : (running ? (isInhale ? "慢慢吸气" : "缓缓呼气") : "准备开始"))
                                .font(DS.Typography.title.weight(.bold))
                                .foregroundStyle(DS.Palette.text1)
                            if running {
                                Text("\(phaseRemaining)s · 第 \(cycle)/\(totalCycles) 轮")
                                    .font(DS.Typography.numericSmall)
                                    .foregroundStyle(DS.Palette.text3)
                            } else {
                                Text("60 秒 · 零通知零打扰")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                        }
                    }

                    Spacer()

                    VStack(spacing: DS.Spacing.control) {
                        if completed {
                            Button {
                                DSHaptics.tap()
                                dismiss()
                                AppFlowCoordinator.shared.activeSheet = .faceDownFocus
                            } label: {
                                Label("顺手开启 5 分钟扣桌轻量启动", systemImage: "play.fill")
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("先休息一下") {
                                dismiss()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        } else if running {
                            Button("暂停结束") {
                                stopLoop()
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        } else {
                            Button {
                                startLoop()
                            } label: {
                                Label("开始 60 秒闭眼呼吸", systemImage: "wind")
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                    .padding(.horizontal, DS.Spacing.airy)
                    .padding(.bottom, DS.Layout.section)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        stopLoop()
                        dismiss()
                    }
                    .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .onDisappear {
            stopLoop()
        }
    }

    private func startLoop() {
        stopLoop()
        completed = false
        running = true
        loopTask = Task { @MainActor in
            for idx in 1...totalCycles {
                guard !Task.isCancelled else { return }
                cycle = idx

                // 吸气 4 秒
                isInhale = true
                TodayOSHapticsEngine.shared.playBreathWave(inhale: true, duration: TimeInterval(inhaleSeconds))
                withAnimation(.easeInOut(duration: Double(inhaleSeconds))) {
                    circleScale = 1.05
                }
                for s in stride(from: inhaleSeconds, through: 1, by: -1) {
                    guard !Task.isCancelled else { return }
                    phaseRemaining = s
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }

                // 呼气 6 秒
                isInhale = false
                TodayOSHapticsEngine.shared.playBreathWave(inhale: false, duration: TimeInterval(exhaleSeconds))
                withAnimation(.easeInOut(duration: Double(exhaleSeconds))) {
                    circleScale = 0.58
                }
                for s in stride(from: exhaleSeconds, through: 1, by: -1) {
                    guard !Task.isCancelled else { return }
                    phaseRemaining = s
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
            running = false
            completed = true
            GlobalToastCenter.shared.show("已完成 60 秒呼吸减压，状态回稳")
        }
    }

    private func stopLoop() {
        loopTask?.cancel()
        loopTask = nil
        running = false
        withAnimation(.easeOut(duration: 0.3)) {
            circleScale = 0.62
        }
    }
}
