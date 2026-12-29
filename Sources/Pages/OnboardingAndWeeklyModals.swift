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
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: icon)
                        .font(DS.Typography.reading.weight(.bold))
                        .foregroundStyle(DS.Palette.accent)
                        .frame(width: 34, height: 34)
                        .background(DS.Palette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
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
                        HStack(spacing: DS.Spacing.tight) {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(DS.Typography.caption)
                            Text(actionTitle)
                                .font(DS.Typography.caption.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.sm)
                        .background(DS.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, DS.Spacing.xxs)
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
            VStack(spacing: DS.Spacing.airy) {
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
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.text3)
                }
                .padding(.horizontal, DS.Layout.section)
                .padding(.top, DS.Spacing.lg)

                TabView(selection: $step) {
                    ForEach(Array(slides.enumerated()), id: \.offset) { idx, s in
                        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                            Spacer(minLength: 10)
                            Image(systemName: s.icon)
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 78, height: 78)
                                .background(DS.Palette.accentSoft)
                                .overlay(RoundedRectangle(cornerRadius: DS.Layout.tile).stroke(DS.Palette.accent.opacity(0.45), lineWidth: 1.2))
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.tile))

                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                Text(s.code)
                                    .font(DS.Typography.label)
                                    .tracking(1.8)
                                    .foregroundStyle(DS.Palette.brass)
                                Text(s.title)
                                    .font(DS.Typography.display.weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                                Text(s.desc)
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text3)
                                    .lineSpacing(5)
                            }

                            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                                ForEach(s.highlights, id: \.self) { h in
                                    HStack(alignment: .top, spacing: DS.Spacing.sm) {
                                        FourPointStarShape()
                                            .fill(DS.Palette.accent)
                                            .frame(width: 8, height: 8)
                                            .padding(.top, DS.Spacing.xs)
                                        Text(h)
                                            .font(DS.Typography.body)
                                            .foregroundStyle(DS.Palette.text2)
                                    }
                                }
                            }
                            .padding(DS.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.control)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                            Spacer()
                        }
                        .padding(.horizontal, DS.Layout.section)
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // 底部进度与按钮
                VStack(spacing: DS.Spacing.md) {
                    HStack(spacing: DS.Spacing.tight) {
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
                            .font(DS.Typography.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DS.Layout.section)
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

    static func shouldShowThisWeek(_ scope: String) -> Bool {
        let last = UserDefaults.standard.string(forKey: "todayos.v2.weeklyDigest.lastShown." + scope) ?? ""
        return last != currentWeekKey
    }

    static func markShown(_ scope: String) {
        UserDefaults.standard.set(currentWeekKey, forKey: "todayos.v2.weeklyDigest.lastShown." + scope)
    }
}
