import SwiftUI

// MARK: - 通用工业风空状态引导组件

struct IndustrialEmptyStateView: View {
    let code: String
    let icon: String
    let title: String
    let guidance: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DS.Palette.accent)
                        .frame(width: 34, height: 34)
                        .background(DS.Palette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(code)
                            .font(DS.Typography.tag)
                            .tracking(1.6)
                            .foregroundStyle(DS.Palette.accent)
                        Text(title)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                }

                Text(guidance)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(4)

                if let actionTitle, let action {
                    Button {
                        DSHaptics.light()
                        action()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 13))
                            Text(actionTitle)
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(DS.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - 首次使用新手引导画面（3 步工业风）

struct OnboardingFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("todayos.v2.onboarding.done") private var onboardingDone = false
    @State private var step: Int = 0

    private struct Slide {
        let code: String
        let icon: String
        let title: String
        let desc: String
        let highlights: [String]
    }

    private let slides: [Slide] = [
        Slide(
            code: "STEP 01 / COMMAND",
            icon: "scope",
            title: "工业心流指挥台",
            desc: "每天打开即可看到经过多维算法排序的首选行动、今日任务与每日名句，告别选择困难。",
            highlights: ["顶部横滑导航栏支持切换简略模式或隐藏选项", "左上角三横杠随时滑出全局侧边栏", "零延迟 Tab 保活，切换丝滑不卡顿"]
        ),
        Slide(
            code: "STEP 02 / PALETTE",
            icon: "paintpalette.fill",
            title: "双模式工业艺术美学",
            desc: "日间采用精密白瓷蓝图风格，夜间可在「黑金 / 黑红 / 钛银」三套工业配色间自由切换。",
            highlights: ["侧边栏底部或设置页一键实时换肤", "全站重构字阶与数据等宽排版", "学习、记账、运动与阅读视觉高度统一"]
        ),
        Slide(
            code: "STEP 03 / ECOSYSTEM",
            icon: "sparkles.rectangle.stack.fill",
            title: "学习 · 记账 · 运动 · 阅读全闭环",
            desc: "一站式掌控高中生活：生活费预算与多阶段存钱目标动态预测、Keep 风格 Do Sports 运动馆、电子书与漫画书架。",
            highlights: ["每周首次进入主页自动弹出本周学情周报", "记账本与 Windows 端 E2EE 加密互通", "无数据模块均提供明确启用引导"]
        )
    ]

    var body: some View {
        ZStack {
            DS.Palette.void.ignoresSafeArea()
            VStack(spacing: 20) {
                HStack {
                    Text("TODAY OS · ONBOARDING")
                        .font(DS.Typography.label)
                        .tracking(2.0)
                        .foregroundStyle(DS.Palette.accent)
                    Spacer()
                    Button("跳过") {
                        onboardingDone = true
                        dismiss()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.text3)
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)

                TabView(selection: $step) {
                    ForEach(Array(slides.enumerated()), id: \.offset) { idx, s in
                        VStack(alignment: .leading, spacing: 18) {
                            Spacer(minLength: 10)
                            Image(systemName: s.icon)
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 78, height: 78)
                                .background(DS.Palette.accentSoft)
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(DS.Palette.accent.opacity(0.45), lineWidth: 1.2))
                                .clipShape(RoundedRectangle(cornerRadius: 16))

                            VStack(alignment: .leading, spacing: 8) {
                                Text(s.code)
                                    .font(DS.Typography.label)
                                    .tracking(1.8)
                                    .foregroundStyle(DS.Palette.brass)
                                Text(s.title)
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(DS.Palette.text1)
                                Text(s.desc)
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text3)
                                    .lineSpacing(5)
                            }

                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(s.highlights, id: \.self) { h in
                                    HStack(alignment: .top, spacing: 8) {
                                        FourPointStarShape()
                                            .fill(DS.Palette.accent)
                                            .frame(width: 8, height: 8)
                                            .padding(.top, 5)
                                        Text(h)
                                            .font(DS.Typography.body)
                                            .foregroundStyle(DS.Palette.text2)
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DS.Palette.separator, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                            Spacer()
                        }
                        .padding(.horizontal, 22)
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // 底部进度与按钮
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        ForEach(0..<slides.count, id: \.self) { i in
                            Capsule()
                                .fill(i == step ? DS.Palette.accent : DS.Palette.separator)
                                .frame(width: i == step ? 24 : 8, height: 5)
                                .animation(.spring(response: 0.25), value: step)
                        }
                    }

                    Button {
                        DSHaptics.light()
                        if step < slides.count - 1 {
                            withAnimation { step += 1 }
                        } else {
                            onboardingDone = true
                            dismiss()
                        }
                    } label: {
                        Text(step < slides.count - 1 ? "下一步" : "进入 Today OS")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 26)
            }
        }
    }
}

// MARK: - 每周首次进入主页的居中周报弹窗

enum WeeklyDigestTracker {
    static var currentWeekKey: String {
        let cal = Calendar(identifier: .iso8601)
        let now = Date()
        let y = cal.component(.yearForWeekOfYear, from: now)
        let w = cal.component(.weekOfYear, from: now)
        return String(format: "%04d-W%02d", y, w)
    }

    static func shouldShowThisWeek() -> Bool {
        let last = UserDefaults.standard.string(forKey: "todayos.v2.weeklyDigest.lastShown") ?? ""
        return last != currentWeekKey
    }

    static func markShown() {
        UserDefaults.standard.set(currentWeekKey, forKey: "todayos.v2.weeklyDigest.lastShown")
    }
}

struct WeeklyDigestModalView: View {
    let completedCount: Int
    let totalCount: Int
    let balanceText: String
    let onOpenDetail: () -> Void
    let onDismiss: () -> Void
    @ObservedObject private var deep = TodayDeepIntelligenceEngine.shared
    @State private var strategyApplied = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("WEEKLY INSIGHT · \(WeeklyDigestTracker.currentWeekKey)")
                            .font(DS.Typography.tag)
                            .tracking(1.8)
                            .foregroundStyle(DS.Palette.accent)
                        Text("本周多维因果归因周报")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    Button { onDismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 28, height: 28)
                            .background(DS.Palette.card3)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    digestStat(title: "今日完成", value: "\(completedCount)/\(max(1, totalCount))", tint: DS.Palette.success)
                    digestStat(title: "心流就绪", value: "\(deep.readiness.score)分", tint: DS.Palette.accent)
                    digestStat(title: "当前余额", value: balanceText, tint: DS.Palette.brass)
                }

                if !deep.weeklyInsights.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(deep.weeklyInsights.prefix(3)) { ins in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("✦ \(ins.tag) · \(ins.headline)")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(ins.isPositive ? DS.Palette.success : DS.Palette.warning)
                                Text(ins.detail)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DS.Palette.text3)
                                    .lineLimit(2)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }

                Button {
                    deep.applyWeeklyOptimizationStrategy()
                    strategyApplied = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: strategyApplied ? "checkmark.seal.fill" : "wand.and.stars")
                        Text(strategyApplied ? "已将调优策略写入下周算法权重" : "一键采纳下周自适应调优策略")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(strategyApplied ? DS.Palette.success : DS.Palette.brass)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(DS.Palette.card3)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DS.Palette.brass.opacity(0.45), lineWidth: 0.9))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Button {
                        onDismiss()
                    } label: {
                        Text("稍后再看")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(DS.Palette.text2)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    Button {
                        DSHaptics.light()
                        onOpenDetail()
                    } label: {
                        Text("查看详细周报")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(maxWidth: 356)
            .background(DS.Palette.card)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(DS.Palette.accent.opacity(0.55), lineWidth: 1.2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.45), radius: 26, x: 0, y: 12)
            .padding(.horizontal, 20)
        }
    }

    private func digestStat(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(DS.Palette.card3)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
