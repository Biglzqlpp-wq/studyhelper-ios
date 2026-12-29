import SwiftUI

// MARK: - 主页头部

struct HomeHeader: View {
    @EnvironmentObject private var store: LocalStore

    var streak: Int
    var line: String

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            AvatarButton(size: 50)

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(greeting)
                    .font(DS.Typography.reading.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                Text(line)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineLimit(2)
                    .lineSpacing(2)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                Text("\(streak)")
                    .font(DS.Typography.numericSmall)
                    .foregroundStyle(streak > 0 ? DS.Palette.accent : DS.Palette.text3)
                Text("STREAK / 天")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }
}

// MARK: - 今日卡

struct TodayActionCard: View {
    enum Action {
        case timer
        case overdue
        case vocab
        case daily3
    }

    let action: Action
    let title: String
    let hint: String
    let primary: String

    var body: some View {
        DSCard {
            ZStack(alignment: .bottomTrailing) {
                Text("Ω")
                    .font(.system(size: 110, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.028))
                    .offset(x: 14, y: 32)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.tight) {
                        Rectangle()
                            .fill(DS.Palette.accent)
                            .frame(width: 4, height: 4)
                            .rotationEffect(.degrees(45))
                        Text("TODAY / 今日行动")
                            .font(DS.Typography.label)
                            .tracking(1.8)
                            .foregroundStyle(DS.Palette.text4)
                    }

                    Text(title)
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .minimumScaleFactor(0.9)

                    Text(hint)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)

                    NavigationLink {
                        destination
                    } label: {
                        HStack(spacing: DS.Spacing.tight) {
                            Text(primary)
                            Spacer()
                            Text("GO")
                                .font(DS.Typography.tag)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .padding(.top, DS.Spacing.xxs)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var destination: some View {
        switch action {
        case .vocab:
            VocabPage()
        case .daily3:
            DailyThreePage()
        case .timer, .overdue:
            TimerPage()
        }
    }
}

// MARK: - 词汇卡

struct VocabHomeCard: View {
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        let snap = VocabState(raw: store.rawValue(forKey: "ios.vocab"))
        let dailyNew = VocabSettings.dailyNewWords(from: store.rawValue(forKey: "ios.settings"))
        let today = snap.todayRecord()
        let due = snap.dueWords().count
        let active = snap.activeDays(in: 7)

        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "VOCAB / 今日词汇", tag: "STREAK \(snap.streak)")

                HStack(spacing: DS.Spacing.md) {
                    ring(progress: Double(active) / 7.0, text: "\(active)/7")

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack(spacing: DS.Spacing.tight) {
                            Text("\(today.newCount) / \(dailyNew)")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(DS.Palette.text1)
                            Text("今日新词")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        HStack(spacing: DS.Spacing.tight) {
                            Text("\(due)")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(due > 0 ? DS.Palette.accent : DS.Palette.text2)
                            Text("待复习")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        Text(due > 0 ? "先清到期复习，再学新词。" : "今天没有到期的词，直接学新词。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                    }

                    Spacer(minLength: 0)
                }

                NavigationLink {
                    VocabPage()
                } label: {
                    Text(today.doneCount > 0 ? "继续背词" : "开始今日词汇")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private func ring(progress: Double, text: String) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: 5)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(DS.Palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .shadow(color: DS.Palette.accent.opacity(0.35), radius: 5)
            VStack(spacing: 1) {
                Text(text)
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                Text("7D")
                    .font(.system(size: 6, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.Palette.text5)
            }
        }
        .frame(width: 62, height: 62)
    }
}

// MARK: - 用时卡

struct TimeHomeCard: View {
    @EnvironmentObject private var store: LocalStore

    @State private var showSheet = false

    var body: some View {
        let totals = SubjectTimeData.summary(store, days: 7)
        let sum = totals.reduce(0) { $0 + $1.minutes }

        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "TIME / 本周科目用时", tag: "自报口径")

                if totals.isEmpty {
                    Text("本周还没有用时记录。开始一次计时，或手动补录一段。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(totals.prefix(4)) { item in
                        VStack(spacing: DS.Spacing.xs) {
                            HStack {
                                Text(item.subject)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Text("\(item.minutes) 分 · \(item.sourceText)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            LSProgressBar(value: sum == 0 ? 0 : Double(item.minutes) / Double(sum),
                                          tint: DS.Palette.subject(item.subject),
                                          height: 3)
                        }
                    }

                    HStack {
                        Text("本周合计")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                        Spacer()
                        Text("\(sum) 分钟")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text2)
                    }
                    .padding(.top, DS.Spacing.xxs)
                }

                Button {
                    showSheet = true
                } label: {
                    Text("补录一段用时").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
        .sheet(isPresented: $showSheet) {
            SubjectTimeSheet()
        }
    }
}

// MARK: - 建议卡

struct HomeSuggestionCard: View {
    @EnvironmentObject private var store: LocalStore

    @State private var expanded: String?

    private struct Suggestion: Identifiable {
        let id: String
        let text: String
        let reason: String
    }

    var body: some View {
        let items = suggestions

        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "SUGGESTION / 今日建议", tag: items.isEmpty ? "数据不足" : "\(items.count) 条")

                if items.isEmpty {
                    Text("再记录 3 天，建议会更准。现在先去完成今天的一个最小动作。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            HStack(alignment: .top, spacing: DS.Spacing.tight) {
                                Rectangle()
                                    .fill(DS.Palette.accent)
                                    .frame(width: 2, height: 13)
                                    .padding(.top, DS.Spacing.xxs)
                                Text(item.text)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }

                            if expanded == item.id {
                                Text(item.reason)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                                    .lineSpacing(3)
                                    .padding(.leading, DS.Spacing.sm)
                                    .transition(.opacity)
                            }

                            HStack(spacing: DS.Spacing.md) {
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        expanded = (expanded == item.id) ? nil : item.id
                                    }
                                } label: {
                                    Text(expanded == item.id ? "收起依据" : "查看依据")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    dismiss(item.id)
                                } label: {
                                    Text("忽略 3 天")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                }
                                .buttonStyle(.plain)

                                Spacer()
                            }
                            .padding(.leading, DS.Spacing.sm)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 规则

    private var suggestions: [Suggestion] {
        let today = VocabDate.key()
        let dismissed = (store.rawValue(forKey: "ios.suggestions") as? [String: String]) ?? [:]
        var out: [Suggestion] = []

        func isDismissed(_ id: String) -> Bool {
            guard let day = dismissed[id] else { return false }
            return VocabDate.gap(from: day, to: today) < 3
        }

        // 1) 词汇积压
        let snap = VocabState(raw: store.rawValue(forKey: "ios.vocab"))
        let due = snap.dueWords(today: today).count
        if due > 50 && !isDismissed("vocab.backlog") {
            out.append(Suggestion(id: "vocab.backlog",
                                  text: "待复习 \(due) 个，今天先清 20 个。",
                                  reason: "依据：ios.vocab 中 nextDue ≤ 今天的词共 \(due) 个；一次清 20 个可以避免打断其它安排。"))
        }

        // 2) 任务逾期
        let todayTaskKey = TaskDate.taskKey(for: Date())
        let overdue = store.allTasks().filter { task in
            task.date < todayTaskKey &&
            store.status(for: task.id) != "done" &&
            store.status(for: task.id) != "stopped"
        }
        if overdue.count > 0 && !isDismissed("task.overdue") {
            out.append(Suggestion(id: "task.overdue",
                                  text: "有 \(overdue.count) 个任务已逾期，先处理最短的那个。",
                                  reason: "依据：计划里日期早于今天且未完成的任务 \(overdue.count) 个，最近一个在 \(overdue.first?.date ?? "—")。"))
        }

        // 3) 科目断档
        if let gap = SubjectTimeData.gaps(store, days: 3, today: today).first,
           !isDismissed("subject.gap") {
            out.append(Suggestion(id: "subject.gap",
                                  text: "\(gap) 已经 3 天没排时间，今天先做 20 分钟。",
                                  reason: "依据：ios.subjectTime 里 \(gap) 有历史记录，但最近 3 天为 0。"))
        }

        // 4) 睡眠不足
        let recentSleep = store.sleepEntries().prefix(3).map(\.hours)
        if recentSleep.count >= 2, recentSleep.allSatisfy({ $0 < 6.5 }), !isDismissed("sleep.low") {
            out.append(Suggestion(id: "sleep.low",
                                  text: "睡眠偏少，今天把任务压缩到 2 个。",
                                  reason: "依据：最近 \(recentSleep.count) 天睡眠均低于 6.5 小时（\(recentSleep.map { String(format: "%.1f", $0) }.joined(separator: " / "))）。"))
        }

        // 5) 词汇中断
        if snap.streak == 0, snap.entries.count > 0, !isDismissed("vocab.streak") {
            out.append(Suggestion(id: "vocab.streak",
                                  text: "词汇连续天数断了，今天背 5 个就能接上。",
                                  reason: "依据：ios.vocab.streak = 0，已有 \(snap.entries.count) 个词的历史进度，历史不会被清零。"))
        }

        return Array(out.prefix(3))
    }

    private func dismiss(_ id: String) {
        var dismissed = (store.rawValue(forKey: "ios.suggestions") as? [String: String]) ?? [:]
        dismissed[id] = VocabDate.key()
        store.setRawValue(dismissed, forKey: "ios.suggestions")
    }
}

// MARK: - 手动补录

struct SubjectTimeSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var subject = "数学"
    @State private var minutes = 30
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    Text("手动补录")
                        .font(DS.Typography.reading.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("用于补平时没计时到的科目。来源会标记为「手动」，不会伪装成系统读取。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("科目")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        Picker("科目", selection: $subject) {
                            ForEach(SubjectTimeData.subjects, id: \.self) { item in
                                Text(item).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("时长")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        HStack(spacing: DS.Spacing.control) {
                            Button { minutes = max(5, minutes - 5) } label: {
                                Text("− 5").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Text("\(minutes) 分")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(DS.Palette.text1)
                                .frame(minWidth: 70)

                            Button { minutes = min(300, minutes + 5) } label: {
                                Text("+ 5").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("日期")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        DatePicker("日期", selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .tint(DS.Palette.accent)
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("备注（选填）")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                        TextField("例如：晚自习第 2 节", text: $note)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text2)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.card3)
                    }

                    Button {
                        SubjectTimeData.add(subject: subject,
                                            minutes: minutes,
                                            date: EventDate.dayKey(date),
                                            source: "manual",
                                            note: note,
                                            store: store)
                        dismiss()
                    } label: {
                        Text("保存").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                }
                .padding(DS.Spacing.lg)
            }
            .background(DS.Palette.canvas)
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .studyToneColorScheme()
    }
}
