import SwiftUI

// MARK: - Do Sports（参考 Keep 核心架构：今日目标环 + 快速开练 + 高中体测课程 + 实时训练计时器）

enum SportCategory: String, CaseIterable, Identifiable, Codable {
    case run     = "跑步"
    case rope    = "跳绳"
    case core    = "核心力量"
    case stretch = "课间拉伸"
    case hiit    = "HIIT 燃脂"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .run:     return "figure.run"
        case .rope:    return "figure.jumprope"
        case .core:    return "figure.core.training"
        case .stretch: return "figure.cooldown"
        case .hiit:    return "flame.fill"
        }
    }

    /// 估算每分钟消耗千卡
    var kcalPerMin: Double {
        switch self {
        case .run:     return 9.5
        case .rope:    return 11.5
        case .core:    return 6.8
        case .stretch: return 3.2
        case .hiit:    return 12.2
        }
    }
}

struct WorkoutLogEntry: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var category: SportCategory
    var durationSec: Int
    var calories: Int
    var dateKey: String
    var createdAt: Date
}

struct KeepCoursePreset: Identifiable {
    let id: String
    let title: String
    let category: SportCategory
    let minutes: Int
    let level: String
    let steps: [String]
}

@MainActor
final class DoSportsStore: ObservableObject {
    static let shared = DoSportsStore()
    @Published private(set) var logs: [WorkoutLogEntry] = []
    @Published var dailyGoalMinutes: Int = 30 {
        didSet { UserDefaults.standard.set(dailyGoalMinutes, forKey: "todayos.dosports.goalMin") }
    }

    private let logsKey = "todayos.dosports.logs.v1"

    private init() {
        let g = UserDefaults.standard.integer(forKey: "todayos.dosports.goalMin")
        if g > 0 { dailyGoalMinutes = g }
        if let d = UserDefaults.standard.data(forKey: logsKey),
           let arr = try? JSONDecoder().decode([WorkoutLogEntry].self, from: d) {
            logs = arr
        }
    }

    var todayKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var todayMinutes: Int {
        logs.filter { $0.dateKey == todayKey }.reduce(0) { $0 + $1.durationSec } / 60
    }

    var todayCalories: Int {
        logs.filter { $0.dateKey == todayKey }.reduce(0) { $0 + $1.calories }
    }

    var weekTotalMinutes: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
        return logs.filter { $0.createdAt >= cutoff }.reduce(0) { $0 + $1.durationSec } / 60
    }

    func record(title: String, category: SportCategory, durationSec: Int) {
        let safeSec = max(10, durationSec)
        let kcal = max(1, Int((Double(safeSec) / 60.0 * category.kcalPerMin).rounded()))
        let entry = WorkoutLogEntry(
            id: UUID().uuidString,
            title: title,
            category: category,
            durationSec: safeSec,
            calories: kcal,
            dateKey: todayKey,
            createdAt: Date()
        )
        logs.insert(entry, at: 0)
        if let d = try? JSONEncoder().encode(logs) {
            UserDefaults.standard.set(d, forKey: logsKey)
        }
    }

    static let presets: [KeepCoursePreset] = [
        KeepCoursePreset(id: "c1", title: "课间 5 分钟肩颈脊柱唤醒", category: .stretch, minutes: 5, level: "K1 零基础",
                         steps: ["颈部左右缓慢侧拉 45s", "双臂扩胸沉肩 45s", "猫牛式脊柱放松 60s", "站姿体侧伸展 60s", "深呼吸收操 30s"]),
        KeepCoursePreset(id: "c2", title: "高中体测 1000m/800m 耐力配速跑", category: .run, minutes: 15, level: "K2 进阶",
                         steps: ["慢跑动态热身 3min", "匀速有氧配速跑 8min", "最后 400m 变速冲刺 2min", "慢走拉伸小腿 2min"]),
        KeepCoursePreset(id: "c3", title: "10 分钟燃脂跳绳间歇训练", category: .rope, minutes: 10, level: "K2 燃脂",
                         steps: ["双脚并跳热身 2min", "快跳 45s + 休 15s × 6 组", "放松抖腿与跟腱拉伸 2min"]),
        KeepCoursePreset(id: "c4", title: "引体向上与核心力量强化", category: .core, minutes: 12, level: "K3 强化",
                         steps: ["平板支撑 60s × 2", "卷腹 / 仰卧起坐 20次 × 3", "标准俯卧撑 / 跪姿 15次 × 3", "背部牵拉放松 2min"]),
        KeepCoursePreset(id: "c5", title: "考前解压 8 分钟 HIIT", category: .hiit, minutes: 8, level: "K3 高效",
                         steps: ["开合跳 45s", "高抬腿 45s", "深蹲跳 40s", "波比跳 35s", "循环 2 轮 + 深度拉伸"])
    ]
}

struct DoSportsHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var sports = DoSportsStore.shared
    @State private var selectedSection: String = "plan"
    @State private var activeWorkout: KeepCoursePreset? = nil

    var body: some View {
        LSPage(no: "07", en: "DO SPORTS · KEEP", title: "运动与训练馆",
               subtitle: "对标 Keep 节奏 · 体测专项、课间拉伸与实时燃脂计时。",
               sideTop: "\(sports.todayMinutes)/\(sports.dailyGoalMinutes)m", sideBottom: "ACTIVE", back: true) {

            // Do Sports 工业动能视觉头卡
            let isDay = (colorScheme == .light)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("DO SPORTS · KEEP ENGINE")
                    .font(DS.Typography.tag)
                    .foregroundStyle(isDay ? Color(hex: 0x8A5E0A) : DS.Palette.accent)
                Text("高中生体测专项 · 课间唤醒 & 燃脂计时")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                Text("今日已运动 \(sports.todayMinutes) 分钟 · 消耗 \(sports.todayCalories) 千卡")
                    .font(DS.Typography.micro)
                    .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.80))
            }
            .padding(DS.Spacing.md)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isDay ? "StarWolfSettingsBannerDay" : "IndustrialSportsBanner")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isDay
                                ? [Color.white.opacity(0.92), Color.white.opacity(0.55), Color.white.opacity(0.10)]
                                : [Color(hex: 0x090C10, opacity: 0.88), Color(hex: 0x090C10, opacity: 0.50), Color(hex: 0x090C10, opacity: 0.12)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous).stroke(DS.Palette.accent.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

            SectionTopBar(
                scopeKey: "dosports_tabs",
                items: [
                    SectionTopBarItem(id: "plan", title: "今日开练", icon: "flame.fill"),
                    SectionTopBarItem(id: "courses", title: "体测课程库", icon: "list.bullet.rectangle.portrait"),
                    SectionTopBarItem(id: "logs", title: "运动记录", icon: "clock.arrow.circlepath")
                ],
                selectedID: $selectedSection
            )

            // 今日运动环总览卡
            DSCard {
                HStack(spacing: DS.Layout.gutter) {
                    let ratio = min(1.0, Double(sports.todayMinutes) / Double(max(1, sports.dailyGoalMinutes)))
                    ZStack {
                        Circle()
                            .stroke(DS.Palette.separator, lineWidth: 9)
                        Circle()
                            .trim(from: 0, to: ratio)
                            .stroke(DS.Palette.success, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.spring(response: 0.45), value: ratio)
                        VStack(spacing: 1) {
                            Text("\(sports.todayMinutes)")
                                .font(DS.Typography.title.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.text1)
                            Text("分钟")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                    .frame(width: 82, height: 82)

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("TODAY ENERGY RING")
                            .font(DS.Typography.tag)
                            .tracking(1.5)
                            .foregroundStyle(DS.Palette.success)
                        HStack(spacing: DS.Spacing.md) {
                            metricMini(label: "今日消耗", value: "\(sports.todayCalories) kcal")
                            metricMini(label: "近7天累计", value: "\(sports.weekTotalMinutes) min")
                        }
                        Text("目标 \(sports.dailyGoalMinutes) 分钟/天 · 运动完精力更稳")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 0)
                }
            }

            if selectedSection == "plan" {
                // 快速自由开练 5 模式
                LSSection(index: "01", title: "快速自由开练", trailing: "QUICK START")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: DS.Spacing.sm) {
                    ForEach(SportCategory.allCases) { cat in
                        Button {
                            DSHaptics.light()
                            activeWorkout = KeepCoursePreset(
                                id: "free-\(cat.rawValue)",
                                title: "自由\(cat.rawValue)训练",
                                category: cat,
                                minutes: 15,
                                level: "自由计时",
                                steps: ["动态热身 2 分钟", "保持均匀呼吸进行\(cat.rawValue)", "结束前慢速拉伸放松"]
                            )
                        } label: {
                            VStack(spacing: DS.Spacing.tight) {
                                Image(systemName: cat.icon)
                                    .font(DS.Typography.headline.weight(.semibold))
                                    .foregroundStyle(DS.Palette.accent)
                                Text(cat.rawValue)
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                                Text("\(Int(cat.kcalPerMin)) 千卡/分")
                                    .font(DS.Typography.micro.monospaced())
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .background(DS.Palette.card)
                            .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.separator, lineWidth: 0.9))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if selectedSection == "plan" || selectedSection == "courses" {
                LSSection(index: "02", title: "高中生专属体测 & 解压课程", trailing: "COURSES")
                VStack(spacing: DS.Spacing.control) {
                    ForEach(DoSportsStore.presets) { course in
                        Button {
                            DSHaptics.light()
                            activeWorkout = course
                        } label: {
                            DSCard(padding: DS.Layout.gutter) {
                                HStack(spacing: DS.Spacing.md) {
                                    Image(systemName: course.category.icon)
                                        .font(DS.Typography.headline.weight(.bold))
                                        .foregroundStyle(DS.Palette.success)
                                        .frame(width: 44, height: 44)
                                        .background(DS.Palette.success.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                        Text(course.title)
                                            .font(DS.Typography.body.weight(.bold))
                                            .foregroundStyle(DS.Palette.text1)
                                        HStack(spacing: DS.Spacing.sm) {
                                            Text("\(course.minutes) 分钟")
                                            Text("·")
                                            Text(course.level)
                                            Text("·")
                                            Text("约 \(Int(Double(course.minutes) * course.category.kcalPerMin)) 千卡")
                                        }
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text4)
                                    }
                                    Spacer()
                                    Image(systemName: "play.circle.fill")
                                        .font(DS.Typography.display)
                                        .foregroundStyle(DS.Palette.accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if selectedSection == "logs" {
                LSSection(index: "03", title: "历史训练档案", trailing: "\(sports.logs.count) 次")
                if sports.logs.isEmpty {
                    IndustrialEmptyStateView(
                        code: "SPORTS / NO DATA",
                        icon: "figure.run",
                        title: "还没有运动打卡记录",
                        guidance: "回到「今日开练」选择课间 5 分钟肩颈放松或体测专项课程，完成训练后会自动生成千卡消耗与训练档案。",
                        actionTitle: "去选一节课程",
                        action: { selectedSection = "plan" }
                    )
                } else {
                    VStack(spacing: DS.Spacing.sm) {
                        ForEach(sports.logs) { log in
                            DSCard(padding: DS.Spacing.md) {
                                HStack {
                                    Image(systemName: log.category.icon)
                                        .foregroundStyle(DS.Palette.success)
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(log.title)
                                            .font(DS.Typography.caption.weight(.bold))
                                            .foregroundStyle(DS.Palette.text1)
                                        Text("\(log.dateKey) · \(log.category.rawValue)")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text4)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                                        Text("\(max(1, log.durationSec / 60)) 分钟")
                                            .font(DS.Typography.caption.monospaced().weight(.bold))
                                            .foregroundStyle(DS.Palette.text1)
                                        Text("\(log.calories) kcal")
                                            .font(DS.Typography.micro.monospaced())
                                            .foregroundStyle(DS.Palette.success)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .fullScreenCover(item: $activeWorkout) { preset in
            WorkoutSessionSheet(preset: preset)
        }
    }

    private func metricMini(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(label).font(DS.Typography.micro).foregroundStyle(DS.Palette.text4)
            Text(value).font(DS.Typography.caption.monospaced().weight(.bold)).foregroundStyle(DS.Palette.text1)
        }
    }
}

// MARK: - 实时训练计时器（Keep 风格全屏训练仓）

private struct WorkoutSessionSheet: View {
    let preset: KeepCoursePreset
    @Environment(\.dismiss) private var dismiss
    @State private var elapsedSec: Int = 0
    @State private var isRunning: Bool = true
    @State private var stepIndex: Int = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var formattedTime: String {
        String(format: "%02d:%02d", elapsedSec / 60, elapsedSec % 60)
    }

    private var estKcal: Int {
        Int((Double(elapsedSec) / 60.0 * preset.category.kcalPerMin).rounded())
    }

    var body: some View {
        ZStack {
            DS.Palette.void.ignoresSafeArea()
            VStack(spacing: DS.Layout.section) {
                HStack {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("TRAINING SESSION · \(preset.category.rawValue)")
                            .font(DS.Typography.tag)
                            .tracking(1.6)
                            .foregroundStyle(DS.Palette.success)
                        Text(preset.title)
                            .font(DS.Typography.reading.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 34, height: 34)
                            .background(DS.Palette.card3)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DS.Spacing.airy).padding(.top, DS.Layout.gutter)

                Spacer()

                VStack(spacing: DS.Spacing.sm) {
                    Text(formattedTime)
                        .font(.system(size: 62, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.text1)
                    Text("实时消耗约 \(estKcal) 千卡 · 目标 \(preset.minutes) 分钟")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.success)
                }

                // 动作阶段指引卡
                if !preset.steps.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack {
                            Text("当前动作指引 (\(stepIndex + 1)/\(preset.steps.count))")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            if preset.steps.count > 1 {
                                Button("下一动作 ›") {
                                    stepIndex = (stepIndex + 1) % preset.steps.count
                                }
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(DS.Palette.accent)
                            }
                        }
                        Text(preset.steps[stepIndex])
                            .font(DS.Typography.reading.weight(.semibold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    .padding(DS.Layout.gutter)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .studyPanel(DS.Palette.card,radius:DS.Layout.inset)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.inset))
                    .padding(.horizontal, DS.Spacing.airy)
                }

                Spacer()

                HStack(spacing: DS.Spacing.md) {
                    Button {
                        DSHaptics.light()
                        isRunning.toggle()
                    } label: {
                        Label(isRunning ? "暂停" : "继续", systemImage: isRunning ? "pause.fill" : "play.fill")
                            .font(DS.Typography.body.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)

                    Button {
                        DSHaptics.success()
                        DoSportsStore.shared.record(title: preset.title, category: preset.category, durationSec: max(60, elapsedSec))
                        dismiss()
                    } label: {
                        Label("完成打卡", systemImage: "checkmark.circle.fill")
                            .font(DS.Typography.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .background(DS.Palette.success)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DS.Spacing.airy).padding(.bottom, 28)
            }
        }
        .onReceive(timer) { _ in
            if isRunning { elapsedSec += 1 }
        }
    }
}
