import SwiftUI

// MARK: - 考点复习

enum ReviewTab: String, CaseIterable, Identifiable {
    case today = "今日"
    case plan = "计划"
    case data = "数据"

    var id: String { rawValue }
}

extension ReviewGrade {
    var tint: Color {
        switch self {
        case .again: return DS.Palette.danger
        case .hard: return DS.Palette.warning
        case .good: return DS.Palette.success
        }
    }
}

struct ReviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var tab: ReviewTab = .today
    @State private var showPicker = false
    @State private var showSession = false
    @State private var showSettings = false
    @State private var showScheduler = false
    @State private var sessionKeys: [String] = []
    @State private var manualDate = Date()

    private var today: String { ReviewDate.key() }
    private var due: [ReviewTarget] { review.dueToday() }
    private var allDue: [ReviewTarget] { review.dueToday(limit: false) }

    var body: some View {
        LSPage(no: "15", en: "REVIEW", title: "考点复习",
               subtitle: "三档自测 + 遗忘曲线，按你最该记的考点排。",
               sideTop: "\(review.doc.targets.count) POINTS",
               sideBottom: "SM-2") {
            tabBar
            schedulerEntry

            if review.doc.targets.isEmpty {
                emptyCard
            } else {
                switch tab {
                case .today: todayTab
                case .plan: planTab
                case .data: ReviewDataContent()
                }
            }

            if let message = review.lastMessage {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .onAppear { review.prepare(store: store) }
        .sheet(isPresented: $showPicker) {
            ReviewPickerPage()
                .environmentObject(store)
                .environmentObject(review)
                .environmentObject(sync)
        }
        .sheet(isPresented: $showSession) {
            ReviewSessionPage(keys: sessionKeys)
                .environmentObject(store)
                .environmentObject(review)
                .environmentObject(sync)
        }
        .sheet(isPresented: $showSettings) {
            ReviewSettingsPage()
                .environmentObject(review)
        }
        .sheet(isPresented: $showScheduler) {
            ReviewSchedulerPage()
                .environmentObject(store)
                .environmentObject(review)
                .environmentObject(sync)
        }
    }

    /// 双端同步调度入口：手机只领背诵类，推演类留给电脑。
    private var schedulerEntry: some View {
        DSCard {
            HStack(alignment: .center, spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "SYNC / 双端同步", tag: "服务器")
                    Text("智能复习调度")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Text("错题 / 单词 / 考点共用一条记忆曲线；手机领背诵类，电脑领推演类。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer()
                Button {
                    showScheduler = true
                } label: {
                    Text("打开")
                        .font(DS.Typography.small)
                        .padding(.horizontal, DS.Layout.gutter)
                        .padding(.vertical, DS.Spacing.sm)
                }
                .buttonStyle(.bordered)
                .tint(DS.Palette.accent)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(ReviewTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    VStack(spacing: DS.Spacing.tight) {
                        Text(item.rawValue)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(tab == item ? DS.Palette.text1 : DS.Palette.text4)
                        Rectangle()
                            .fill(tab == item ? DS.Palette.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .padding(.vertical, DS.Spacing.tight)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    // MARK: 今日

    private var todayTab: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                LSKPI(label: "DUE / 今日到期", value: "\(allDue.count)", unit: "项", hot: !allDue.isEmpty)
                LSKPI(label: "OVERDUE / 逾期", value: "\(ReviewEngine.overdueCount(review.doc, today: today))", unit: "项")
                LSKPI(label: "STRENGTH / 强度", value: "\(review.averageStrength)")
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "TODAY / 今日检测",
                                 tag: due.isEmpty ? "已清空" : "限额 \(review.doc.settings.dailyLimit)")

                    if allDue.isEmpty {
                        Text("今天没有到期项。明日预计 \(tomorrowCount) 项。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        Text("新增考点或调高每日上限，会让后续安排更紧凑。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(due.prefix(6)) { target in
                            dueRow(target)
                        }
                        if allDue.count > due.count {
                            Text("还有 \(allDue.count - due.count) 项积压，完成后自动顺延，不会丢。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.brass)
                        }
                        Button {
                            sessionKeys = due.map(\.key)
                            showSession = true
                        } label: {
                            Text("开始复习 \(due.count) 项")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }

                    if review.todayDone > 0 {
                        Text("今天已完成 \(review.todayDone) 项 · \(review.doc.daily[today]?.minutes ?? 0) 分钟")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
            }

            LSSection(index: "01", title: "14 天记忆保持率", trailing: "AVG")
            ReviewRetentionCard()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tomorrowCount: Int {
        review.doc.targets.values.filter { $0.active && $0.nextDue == ReviewDate.add(today, days: 1) }.count
    }

    private func dueRow(_ target: ReviewTarget) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(DS.Palette.subject(target.subject))
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(target.name)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: target.subject, tint: DS.Palette.subject(target.subject))
                    if !target.chapter.isEmpty {
                        Text(target.chapter)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: DS.Spacing.xs) {
                Text("\(target.strength)")
                    .font(DS.Typography.numericSmall)
                    .foregroundStyle(DS.Palette.text2)
                Text(overdueText(target))
                    .font(DS.Typography.label)
                    .foregroundStyle(overdueText(target) == "今天" ? DS.Palette.text4 : DS.Palette.danger)
            }
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func overdueText(_ target: ReviewTarget) -> String {
        let days = ReviewDate.gap(from: target.nextDue, to: today)
        if days <= 0 { return "今天" }
        return "逾期 \(days) 天"
    }

    private var emptyCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "REVIEW / 还没有复习目标", tag: "0")
                Text("从知识网格选几个考点，第一次复习会后自动按遗忘曲线排后续。")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
                Button("选择考点") { showPicker = true }
                    .buttonStyle(LSButtonStyle(kind: .primary))
                Button("复习设置") { showSettings = true }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    // MARK: 计划

    private var planTab: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                LSSection(index: "01", title: "未来 7 天负荷")
                Spacer()
                Button("设置") { showSettings = true }
                    .font(DS.Typography.label)
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Palette.accent)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    ForEach(review.schedulePreview(days: 7)) { day in
                        HStack(spacing: DS.Spacing.sm) {
                            Text(ReviewDate.label(day.date))
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                                .frame(width: 44, alignment: .leading)
                            LSProgressBar(value: Double(day.count) / Double(max(1, review.doc.settings.dailyLimit)),
                                          tint: day.count > 0 ? DS.Palette.accent : DS.Palette.text5,
                                          height: 4)
                            Text("\(day.count) 项")
                                .font(DS.Typography.label)
                                .foregroundStyle(day.count > 0 ? DS.Palette.text2 : DS.Palette.text5)
                                .frame(width: 42, alignment: .trailing)
                        }
                    }
                    Text("自动模式每天最多写入 \(review.doc.settings.autoMaterializeDays) 天、每日上限 \(review.doc.settings.dailyLimit) 项；超出部分留在到期池。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "MANUAL / 只写一次日程", tag: "不排后续")
                    DatePicker("日期", selection: $manualDate, displayedComponents: .date)
                        .font(DS.Typography.body)
                        .tint(DS.Palette.accent)
                    Button("把今日到期写入这天") {
                        let keys = allDue.map(\.key)
                        review.schedule(keys: keys,
                                        date: ReviewDate.key(manualDate),
                                        slot: review.doc.settings.taskSlot,
                                        time: review.doc.settings.taskTime)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(allDue.isEmpty)
                    Text("只生成 1 条聚合任务 + App 内日历，不自动排未来。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
            }

            HStack {
                LSSection(index: "02", title: "复习目标", trailing: "\(review.allTargets.count)")
                Spacer()
                Button("添加") { showPicker = true }
                    .font(DS.Typography.label)
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Palette.accent)
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    ForEach(review.allTargets) { target in
                        targetRow(target)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func targetRow(_ target: ReviewTarget) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(DS.Palette.subject(target.subject))
                .frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(target.name)
                    .font(DS.Typography.body)
                    .foregroundStyle(target.active ? DS.Palette.text1 : DS.Palette.text4)
                    .lineLimit(1)
                Text("\(target.subject) · 强度 \(target.strength) · \(target.intervalDays) 天")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(
                get: { target.autoSchedule },
                set: { review.setAutoSchedule(key: target.key, value: $0) }
            ))
            .labelsHidden()
            .tint(DS.Palette.accent)
            .scaleEffect(0.8)

            Menu {
                Button(target.active ? "暂停复习" : "恢复复习") {
                    review.setActive(key: target.key, value: !target.active)
                }
                Button("移出计划", role: .destructive) {
                    review.removeTarget(key: target.key)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

// MARK: - 选择考点

struct ReviewPickerPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss

    @StateObject private var knowledge = KnowledgeStore()
    @State private var subject: String = KnowledgeSubject.math.rawValue
    @State private var search = ""
    @State private var selected: Set<String> = []
    @State private var mode = "auto"

    private var points: [KnowledgePoint] {
        let all = knowledge.points(for: subject)
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        let key = search.trimmingCharacters(in: .whitespaces)
        return all.filter { $0.name.contains(key) || $0.chapterName.contains(key) }
    }

    var body: some View {
        LSPage(no: "15.2", en: "PICKER", title: "选择考点",
               subtitle: "按科目筛、搜索、多选；加入后按模式排程。",
               sideTop: "\(selected.count) SELECTED",
               sideBottom: "7 SUBJECTS") {
            Picker("模式", selection: $mode) {
                Text("自动规划").tag("auto")
                Text("只写一次").tag("manual")
            }
            .pickerStyle(.segmented)

            subjectBar

            DSCard(padding: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                    TextField("搜索考点或单元", text: $search)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .autocorrectionDisabled()
                }
            }

            DSCard(padding: DS.Spacing.md) {
                if points.isEmpty {
                    EmptyStateView(icon: "point.3.connected.trianglepath.dotted",
                                   title: knowledge.refreshing ? "正在拉取考点" : "这个科目还没有考点缓存",
                                   message: "连上服务后会自动拉取；生物、地理与其它科目独立。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(points) { point in
                            Button {
                                if selected.contains(point.id) {
                                    selected.remove(point.id)
                                } else {
                                    selected.insert(point.id)
                                }
                            } label: {
                                HStack(spacing: DS.Spacing.sm) {
                                    Image(systemName: selected.contains(point.id) ? "checkmark.square.fill" : "square")
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(selected.contains(point.id) ? DS.Palette.accent : DS.Palette.text5)
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(point.name)
                                            .font(DS.Typography.body)
                                            .foregroundStyle(DS.Palette.text1)
                                            .lineLimit(1)
                                        Text(point.chapterName.isEmpty ? "未分单元" : point.chapterName)
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text5)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text("\(point.count) 题")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                .padding(.vertical, DS.Spacing.sm)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }
            }

            Button {
                addSelected()
            } label: {
                Text(selected.isEmpty ? "先选择考点" : "加入 \(selected.count) 个考点")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(selected.isEmpty)

            Text("自动规划会按记忆曲线排未来 \(review.doc.settings.autoMaterializeDays) 天；只写一次不会自动排后续。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
        }
        .task {
            await knowledge.prepare(store: store, sync: sync)
        }
    }

    private var subjectBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(KnowledgeSubject.allCases) { item in
                    let count = knowledge.points(for: item.rawValue).count
                    Button {
                        subject = item.rawValue
                        selected.removeAll()
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Text(item.rawValue)
                                .font(DS.Typography.bodyStrong)
                            Text("\(count)")
                                .font(DS.Typography.label)
                                .foregroundStyle(subject == item.rawValue ? .white.opacity(0.72) : DS.Palette.text5)
                        }
                        .foregroundStyle(subject == item.rawValue ? .white : DS.Palette.text2)
                        .padding(.horizontal, DS.Spacing.control)
                        .padding(.vertical, DS.Spacing.tight)
                        .background(subject == item.rawValue ? DS.Palette.subject(item.rawValue) : DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func addSelected() {
        let chosen = points.filter { selected.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let auto = mode == "auto"
        review.add(points: chosen, subject: subject, autoSchedule: auto)
        if !auto {
            let keys = chosen.map { review.targetKey(subject: subject, pointID: $0.id) }
            review.schedule(keys: keys, date: ReviewDate.key(),
                            slot: review.doc.settings.taskSlot,
                            time: review.doc.settings.taskTime)
        }
        dismiss()
    }
}

// MARK: - 每日自测

struct ReviewSessionPage: View {
    let keys: [String]

    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss

    @State private var index = 0
    @State private var accuracyOn = false
    @State private var accuracy = 0.8
    @State private var feedback: ReviewLog?
    @State private var questions: [ExamQuestion] = []
    @State private var loadingQuestions = false
    @State private var questionError: String?
    @State private var showAnswer = false

    private var current: ReviewTarget? {
        guard keys.indices.contains(index) else { return nil }
        return review.target(key: keys[index])
    }

    var body: some View {
        LSPage(no: "15.1", en: "SESSION", title: "每日检测",
               subtitle: "先回想，再选择。结果会更新记忆强度与下次复习日。",
               sideTop: "\(min(index + 1, keys.count))/\(keys.count)",
               sideBottom: "SM-2") {
            if let target = current {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack(spacing: DS.Spacing.tight) {
                            Chip(text: target.subject, tint: DS.Palette.subject(target.subject))
                            if !target.chapter.isEmpty {
                                Text(target.chapter)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer()
                            Text("强度 \(target.strength)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        Text(target.name)
                            .font(DS.Typography.headline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(3)
                        Text("上次间隔 \(target.intervalDays) 天 · 已复习 \(target.reviewCount) 次 · 忘记 \(target.lapses) 次")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }

                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "QUESTIONS / 本考点题目",
                                     tag: loadingQuestions ? "取题中" : "\(questions.count) 题")
                        if loadingQuestions {
                            HStack(spacing: DS.Spacing.sm) {
                                ProgressView()
                                Text("正在从题库取题…")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        } else if let questionError {
                            Text(questionError)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.danger)
                                .lineSpacing(3)
                            Button("重试") {
                                Task { await loadQuestions() }
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        } else if questions.isEmpty {
                            Text("题库里还没有「\(target.name)」的题目。可以先按印象自评，题目补齐后会自动出现在这里。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(3)
                        } else {
                            ForEach(Array(questions.enumerated()), id: \.element.id) { offset, question in
                                questionBlock(offset: offset, question: question)
                            }
                            Button(showAnswer ? "隐藏答案" : "查看答案") {
                                showAnswer.toggle()
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }

                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        Toggle("填写答对率（可选）", isOn: $accuracyOn)
                            .font(DS.Typography.body)
                            .tint(DS.Palette.accent)
                        if accuracyOn {
                            HStack {
                                Slider(value: $accuracy, in: 0...1, step: 0.05)
                                    .tint(DS.Palette.accent)
                                Text("\(Int(accuracy * 100))%")
                                    .font(DS.Typography.numericSmall)
                                    .foregroundStyle(DS.Palette.text2)
                                    .frame(width: 54, alignment: .trailing)
                            }
                            Text("≥80% 记为记得，50%–79% 记为模糊，<50% 记为忘了。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                        }
                    }
                }

                if let feedback {
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            Text("已记录 · 强度 \(feedback.beforeStrength) → \(feedback.afterStrength)")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.success)
                            Text("间隔 \(feedback.beforeInterval) 天 → \(feedback.afterInterval) 天，下次 \(ReviewDate.label(ReviewDate.add(feedback.date, days: feedback.afterInterval))) 再见。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                            Button(index + 1 >= keys.count ? "完成" : "下一项") {
                                advance()
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                } else {
                    HStack(spacing: DS.Spacing.sm) {
                        ForEach(ReviewGrade.allCases) { grade in
                            Button {
                                submit(grade)
                            } label: {
                                VStack(spacing: DS.Spacing.xs) {
                                    Text(grade.title)
                                        .font(DS.Typography.bodyStrong)
                                    Text(grade.hint)
                                        .font(DS.Typography.label)
                                        .opacity(0.72)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.sm)
                                .foregroundStyle(grade.tint)
                                .background(grade.tint.opacity(0.08))
                                .overlay(Rectangle().stroke(grade.tint.opacity(0.42), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                EmptyStateView(icon: "checkmark.seal", title: "这一组已复习完", message: "强度已更新，回到考点复习查看曲线。")
                Button("返回") { dismiss() }
                    .buttonStyle(LSButtonStyle(kind: .primary))
            }
        }
        .task(id: current?.key) {
            await loadQuestions()
        }
    }

    /// 真取题：优先按考点 id（与服务端「考点清单」的题量同一套匹配），
    /// 再退回 knowledge 标签、题干关键词，最后全科兜底过滤。
    private func loadQuestions() async {
        guard let target = current else {
            questions = []
            return
        }
        questions = []
        questionError = nil
        showAnswer = false
        loadingQuestions = true
        defer { loadingQuestions = false }

        guard let client = await sync.activeClient() else {
            questionError = "还没连上服务端，暂时取不到题目；可以先按印象自评。"
            return
        }
        do {
            var rows: [ExamQuestion] = []
            if !target.pointId.isEmpty {
                rows = try await client.examBank(subject: target.subject,
                                                 point: target.pointId,
                                                 limit: 20).rows
            }
            if rows.isEmpty {
                rows = try await client.examBank(subject: target.subject,
                                                 knowledge: target.name,
                                                 limit: 20).rows
            }
            if rows.isEmpty {
                rows = try await client.examBank(subject: target.subject,
                                                 kw: target.name,
                                                 limit: 20).rows
            }
            if rows.isEmpty {
                let all = try await client.examBank(subject: target.subject, limit: 200).rows
                rows = all.filter { question in
                    question.knowledge.contains(target.name)
                        || question.stem.contains(target.name)
                }
            }
            questions = Array(rows
                .filter { !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .prefix(3))
        } catch {
            questionError = "题目加载失败：\(error.localizedDescription)"
        }
    }

    private func questionBlock(offset: Int, question: ExamQuestion) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.tight) {
                Text("第 \(offset + 1) 题")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                Chip(text: question.typeLabel, tint: DS.Palette.brass)
                Spacer(minLength: 4)
            }
            Text(question.stem)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text1)
                .lineSpacing(4)
            ForEach(Array(question.options.enumerated()), id: \.offset) { optionIndex, option in
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Text(option.k.isEmpty ? Self.optionLetter(optionIndex) : option.k)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text4)
                        .frame(width: 16, alignment: .leading)
                    Text(option.v)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(3)
                }
            }
            if showAnswer {
                Text("答案：\(question.hasAnswer ? (question.answer ?? "") : "暂无")")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.success)
            }
        }
        .padding(.vertical, DS.Spacing.xs)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private static func optionLetter(_ index: Int) -> String {
        let letters = Array("ABCDEFGH")
        return index < letters.count ? String(letters[index]) : "\(index + 1)"
    }

    private func submit(_ grade: ReviewGrade) {
        guard let target = current else { return }
        let mapped: ReviewGrade = accuracyOn
            ? ReviewEngine.grade(accuracy: accuracy, algorithm: review.doc.settings.algorithm)
            : grade
        feedback = review.grade(key: target.key, grade: mapped,
                                 accuracy: accuracyOn ? accuracy : nil)
    }

    private func advance() {
        feedback = nil
        if index + 1 >= keys.count {
            dismiss()
        } else {
            index += 1
        }
    }
}

// MARK: - 复习设置

struct ReviewSettingsPage: View {
    @EnvironmentObject private var review: ReviewStore
    @Environment(\.dismiss) private var dismiss

    @State private var limit = 30
    @State private var days = 7
    @State private var minutes = 3
    @State private var slot = "晚上"
    @State private var time = "20:30"
    @State private var writeTask = true
    @State private var writeCalendar = true
    @State private var mode = "auto"
    @State private var maxInterval = 180
    @State private var efStart = 2.5
    @State private var goodThreshold = 0.8

    var body: some View {
        LSPage(no: "15.3", en: "SETTINGS", title: "复习设置",
               subtitle: "参数都写明默认值与影响；改完立即重排未来任务。",
               sideTop: "DAILY \(limit)",
               sideBottom: "SM-2") {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "MODE / 模式", tag: mode == "auto" ? "自动" : "只写一次")
                    Picker("模式", selection: $mode) {
                        Text("自动规划").tag("auto")
                        Text("只写一次").tag("manual")
                    }
                    .pickerStyle(.segmented)
                    Text(mode == "auto"
                         ? "按曲线自动生成每日复习项，并写入未来 \(days) 天的任务与 App 内日历。"
                         : "只按你指定的日期写一次任务，不自动排后续；自测仍会更新强度。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "PLAN / 排程")
                    row("每日上限", value: "\(limit) 项") {
                        Stepper("", value: $limit, in: 5...100).labelsHidden()
                    }
                    row("自动写入天数", value: "\(days) 天") {
                        Stepper("", value: $days, in: 1...14).labelsHidden()
                    }
                    row("单题预计", value: "\(minutes) 分钟") {
                        Stepper("", value: $minutes, in: 1...20).labelsHidden()
                    }
                    row("复习时段", value: slot) {
                        Picker("", selection: $slot) {
                            Text("上午").tag("上午")
                            Text("下午").tag("下午")
                            Text("晚上").tag("晚上")
                        }
                        .labelsHidden()
                    }
                    HStack {
                        Text("复习时间")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        TextField("20:30", text: $time)
                            .font(DS.Typography.numericSmall)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 76)
                            .textFieldStyle(.plain)
                    }
                    Toggle("写入任务", isOn: $writeTask).tint(DS.Palette.accent)
                    Toggle("写入 App 内日历", isOn: $writeCalendar).tint(DS.Palette.accent)
                    Text("只写 App 内日历，不动系统日历，也不改现有提醒契约。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "ALGORITHM / 遗忘曲线", tag: "可解释")
                    row("EF 初始值", value: String(format: "%.2f", efStart)) {
                        Stepper("", value: $efStart, in: 1.3...2.8, step: 0.05).labelsHidden()
                    }
                    row("最大间隔", value: "\(maxInterval) 天") {
                        Stepper("", value: $maxInterval, in: 30...365, step: 5).labelsHidden()
                    }
                    row("答对率阈值", value: "\(Int(goodThreshold * 100))%") {
                        Stepper("", value: $goodThreshold, in: 0.65...0.95, step: 0.05).labelsHidden()
                    }
                    Text("记得：EF +0.10、间隔按 EF 增长；模糊：EF −0.15、间隔 ×0.6；忘了：EF −0.30、间隔回到 1 天。强度 = 100·ln(1+间隔)/ln(1+最大间隔)，下限 5。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            Button("保存并重排") {
                review.updateSettings { settings in
                    settings.defaultMode = mode
                    settings.dailyLimit = limit
                    settings.autoMaterializeDays = days
                    settings.minutesPerItem = minutes
                    settings.taskSlot = slot
                    settings.taskTime = validTime
                    settings.writeTask = writeTask
                    settings.writeCalendar = writeCalendar
                    settings.algorithm.efStart = efStart
                    settings.algorithm.maxIntervalDays = maxInterval
                    settings.algorithm.goodThreshold = goodThreshold
                }
                dismiss()
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
        }
        .onAppear(perform: load)
    }

    private var validTime: String {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else {
            return "20:30"
        }
        return String(format: "%02d:%02d", parts[0], parts[1])
    }

    private func row<Accessory: View>(_ title: String, value: String,
                                      @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack {
            Text(title)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
            Spacer()
            Text(value)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            accessory()
        }
    }

    private func load() {
        let settings = review.doc.settings
        limit = settings.dailyLimit
        days = settings.autoMaterializeDays
        minutes = settings.minutesPerItem
        slot = settings.taskSlot
        time = settings.taskTime
        writeTask = settings.writeTask
        writeCalendar = settings.writeCalendar
        mode = settings.defaultMode
        maxInterval = settings.algorithm.maxIntervalDays
        efStart = settings.algorithm.efStart
        goodThreshold = settings.algorithm.goodThreshold
    }
}
