import SwiftUI

struct DailyPracticeBar: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.scenePhase) private var phase
    let space: String
    @State private var now = Date()
    @State private var marked: Set<String> = []
    @State private var failed = false

    private var storageKey: String { "todayos.duolingo.days.v1." + space }
    private var day: String { TaskDate.dayKey(for: now) }
    private var done: Bool { marked.contains(day) }
    private var inPlan: Bool { StudyDayRules.hasPractice(store.todayTasks(on: now).map(\.name)) }

    var body: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DS.Spacing.control) { summary; Spacer(minLength: 4); actions }
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) { summary; actions }
                }
                if failed {
                    Text("计划未写入，请刷新后重试。").font(.caption).foregroundStyle(DS.Palette.warning)
                }
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .onChange(of: phase) { _, next in if next == .active { refresh() } }
    }

    private var summary: some View {
        let streak = StudyDayRules.streak(marked, today: now) { TaskDate.dayKey(for: $0) }
        return HStack(spacing: DS.Spacing.sm) {
            Image(systemName: done ? "checkmark.seal.fill" : "flame.fill")
                .foregroundStyle(done ? DS.Palette.success : DS.Palette.brass)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("每日多邻国").font(.subheadline.bold()).foregroundStyle(DS.Palette.text1)
                Text("15 分钟 · 连续 \(streak) 天").font(.caption.monospacedDigit()).foregroundStyle(DS.Palette.text3)
            }
        }.fixedSize(horizontal: true, vertical: false)
    }

    private var actions: some View {
        HStack(spacing: DS.Spacing.sm) {
            Button {
                guard store.spaceID == space else { return }
                refresh()
                if done { marked.remove(day) } else { marked.insert(day) }
                UserDefaults.standard.set(marked.sorted(), forKey: storageKey)
            } label: {
                Text(done ? "已打卡" : "打卡").fixedSize()
            }
            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            .accessibilityLabel(done ? "撤销今日多邻国打卡" : "多邻国打卡")
            Button {
                guard store.spaceID == space else { return }
                refresh()
                guard !inPlan else { return }
                failed = !store.addTask(date: TaskDate.taskKey(for: now), slot: "晚上",
                                        name: StudyDayRules.practiceTitle, type: "计划", subject: "英语", minutes: 15)
            } label: {
                Label(inPlan ? "已加入" : "入计划", systemImage: inPlan ? "checkmark" : "plus").fixedSize()
            }
            .buttonStyle(LSButtonStyle(compact: true))
            .disabled(inPlan)
        }.fixedSize(horizontal: true, vertical: false)
    }

    private func refresh() {
        now = Date()
        marked = Set(UserDefaults.standard.stringArray(forKey: storageKey) ?? [])
        failed = false
    }
}
