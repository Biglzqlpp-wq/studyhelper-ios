import SwiftUI

// MARK: - #15 考前 N 天倒推复习排期生成器（同时向新主页顶部“距下次考倒数 X 天”供电）

@MainActor
final class ExamCountdownStore: ObservableObject {
    static let shared = ExamCountdownStore()

    private enum Keys {
        static let name = "todayos.countdown.exam.name.v1"
        static let date = "todayos.countdown.exam.date.v1"
    }

    @Published var examName: String {
        didSet { UserDefaults.standard.set(examName, forKey: Keys.name) }
    }
    @Published var examDate: Date {
        didSet { UserDefaults.standard.set(examDate.timeIntervalSince1970, forKey: Keys.date) }
    }

    private init() {
        let d = UserDefaults.standard
        examName = d.string(forKey: Keys.name) ?? "下次月考"
        let ts = d.double(forKey: Keys.date)
        if ts > 0 {
            examDate = Date(timeIntervalSince1970: ts)
        } else {
            examDate = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        }
    }

    var daysRemaining: Int {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.startOfDay(for: examDate)
        return max(0, Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0)
    }
}

struct CountdownPlanDay: Identifiable {
    let id = UUID()
    let dayOffset: Int
    let dateKey: String
    let phaseLabel: String
    let tasks: [String]
}

struct ExamCountdownPlannerPage: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var countdown = ExamCountdownStore.shared
    @ObservedObject private var slipStore = ScoreSlipStore.shared

    @State private var selectedSubjects: Set<String> = ["数学", "物理", "英语"]
    @State private var dailyMinutes: Int = 90
    @State private var generatedPlan: [CountdownPlanDay] = []

    private let allSubjects = ["语文", "数学", "英语", "物理", "化学", "生物", "地理"]

    var body: some View {
        LSPage(no: "PLAN", en: "COUNTDOWN", title: "考前倒推复习排期",
               subtitle: "按考试日期反推三阶段复习表：前段清弱章错题 → 中段整卷限时 → 考前一天只看易错字与高频失因。",
               sideTop: "倒数 \(countdown.daysRemaining) 天", sideBottom: countdown.examName, back: true) {

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Text("设置目标考试")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)

                    TextField("考试名称（如 12月月考 / 期末考）", text: $countdown.examName)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    DatePicker("考试日期", selection: $countdown.examDate, in: Date()..., displayedComponents: .date)
                        .font(DS.Typography.body)

                    Stepper("每天可支配复习时长：\(dailyMinutes) 分钟", value: $dailyMinutes, in: 30...240, step: 15)
                        .font(DS.Typography.caption)

                    Text("本次重点考查科目（多选）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: DS.Spacing.tight) {
                        ForEach(allSubjects, id: \.self) { sub in
                            let on = selectedSubjects.contains(sub)
                            Button(sub) {
                                DSHaptics.tap()
                                if on { selectedSubjects.remove(sub) } else { selectedSubjects.insert(sub) }
                            }
                            .font(DS.Typography.caption.weight(on ? .bold : .medium))
                            .foregroundStyle(on ? Color.white : DS.Palette.text2)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(on ? DS.Palette.subject(sub) : DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                    }

                    Button("生成考前 \(max(1, min(14, countdown.daysRemaining))) 天倒推作战表") {
                        DSHaptics.tap()
                        buildBackwardsPlan()
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .buttonStyle(LSButtonStyle(kind: .primary))
                }
            }

            if !generatedPlan.isEmpty {
                LSSection(index: "01", title: "倒推三阶段日程", trailing: "\(generatedPlan.count) 天")
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(generatedPlan) { day in
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                HStack {
                                    Text("D-\(max(1, generatedPlan.count - day.dayOffset)) · \(day.dateKey)")
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.brass)
                                    Spacer()
                                    Text(day.phaseLabel)
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(DS.Palette.success)
                                }
                                ForEach(day.tasks, id: \.self) { t in
                                    Text("• \(t)")
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !generatedPlan.isEmpty {
                StickyBottomActionBar(
                    primaryTitle: "一键导入到学习计划（可随时删除）",
                    primaryIcon: "calendar.badge.plus",
                    primaryAction: { importPlanIntoStore() }
                )
            }
        }
    }

    private func buildBackwardsPlan() {
        let totalDays = max(1, min(14, countdown.daysRemaining))
        let weakSubs = slipStore.hiddenSlideSubjects().map(\.subject)
        var subs = Array(selectedSubjects)
        if subs.isEmpty { subs = ["数学", "物理", "英语"] }
        subs.sort { a, b in
            let aw = weakSubs.contains(a)
            let bw = weakSubs.contains(b)
            return aw && !bw
        }

        var days: [CountdownPlanDay] = []
        for offset in 0..<totalDays {
            let dt = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
            let key = TaskDate.taskKey(for: dt)
            let ratio = Double(offset) / Double(max(1, totalDays - 1))
            let sub = subs[offset % subs.count]

            if offset == totalDays - 1 {
                days.append(CountdownPlanDay(
                    dayOffset: offset,
                    dateKey: key,
                    phaseLabel: "考前收心（绝不开新难题）",
                    tasks: [
                        "古诗文高危易错字 + 英语熟词生义快速过一遍（20m）",
                        "打开「考前 10 分钟急救屏」重温 Top 5 高频失因警钟（15m）",
                        "提前收拾准考证与文具，保证充足睡眠"
                    ]
                ))
            } else if ratio < 0.55 {
                days.append(CountdownPlanDay(
                    dayOffset: offset,
                    dateKey: key,
                    phaseLabel: "阶段一 · 清弱章与旧错题",
                    tasks: [
                        "\(sub) 18 分钟靶向错题短卷独立重做（25m）",
                        "\(sub) 拍书挖空默写核心公式/概念（20m）",
                        "理化生一字之差高频陷阱快刷 10 题（10m）"
                    ]
                ))
            } else {
                days.append(CountdownPlanDay(
                    dayOffset: offset,
                    dateKey: key,
                    phaseLabel: "阶段二 · 限时模拟与采分点",
                    tasks: [
                        "\(sub) 限时选择填空 + 10 秒极速答题卡判分（40m）",
                        "针对本次失分做 2 道换皮同母题检验真掌握（20m）"
                    ]
                ))
            }
        }
        generatedPlan = days
    }

    private func importPlanIntoStore() {
        var added = 0
        for day in generatedPlan {
            for title in day.tasks {
                store.addTask(date: day.dateKey, slot: "考前倒推", name: title, type: "复习", minutes: 25)
                added += 1
            }
        }
        GlobalToastCenter.shared.show("已将 \(added) 项考前倒推任务写入学习计划")
    }
}
