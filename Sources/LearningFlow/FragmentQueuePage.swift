import SwiftUI

// MARK: - 3 碎片学习队列
//
// 1 分钟：公式、单词；3 分钟：错题回顾；5 分钟：考点自述。
// 内容全部来自已有数据：公式卡目录、内置词表、错题本、知识网格缓存。
// 完成记录只记在本机主存档 `ios.fragment.done`，按天保留。

struct FragmentTask: Identifiable, Hashable {
    let id: String
    let minutes: Int
    let kind: String
    let title: String
    let detail: String
    let answer: String
}

@MainActor
enum FragmentQueueBuilder {
    static let doneKey = "ios.fragment.done"

    static func build(store: LocalStore, rotation: Int = 0) -> [FragmentTask] {
        var tasks: [FragmentTask] = []

        let formulas = FormulaCatalog.cards
        for (index, card) in formulas.enumerated() {
            tasks.append(FragmentTask(
                id: "formula:\(card.id)",
                minutes: 1,
                kind: "公式",
                title: "\(card.name)　\(card.expression)",
                detail: "\(card.subject) · 公式卡",
                answer: card.note
            ))
            if index >= 7 { break }
        }

        let words = VocabLibrary.curated
        let wordStart = words.isEmpty ? 0 : abs(rotation) % words.count
        for offset in 0..<min(10, words.count) {
            let word = words[(wordStart + offset) % words.count]
            tasks.append(FragmentTask(
                id: "vocab:\(word.id)",
                minutes: 1,
                kind: "单词",
                title: word.word,
                detail: word.phonetic.isEmpty ? "高考词表" : "\(word.phonetic) · \(word.pos)",
                answer: word.cn + (word.example.isEmpty ? "" : "\n例：\(word.example)")
            ))
        }

        let mistakes = ExamMistakeStore.records(from: store).filter { !$0.mastered }
        for mistake in mistakes.prefix(8) {
            tasks.append(FragmentTask(
                id: "mistake:\(mistake.id)",
                minutes: 3,
                kind: "错题",
                title: preview(mistake.stem, limit: 90),
                detail: "\(mistake.subject) · \(mistake.point) · 第 \(mistake.repeatCount) 次",
                answer: "答案：\(mistake.answer.isEmpty ? "待补" : mistake.answer)\n解析：\(preview(mistake.analysis, limit: 160))"
            ))
        }

        let cache = LFStorage.value(KnowledgeCachePayload.self,
                                    key: "ios.knowledge.points",
                                    store: store)
        if let cache {
            var points: [(String, KnowledgePoint)] = []
            for subject in cache.subjects.keys.sorted() {
                for point in cache.subjects[subject] ?? [] where !point.isPendingQuestions {
                    points.append((subject, point))
                }
            }
            let start = points.isEmpty ? 0 : abs(rotation * 3) % points.count
            for offset in 0..<min(8, points.count) {
                let item = points[(start + offset) % points.count]
                tasks.append(FragmentTask(
                    id: "point:\(item.0)|\(item.1.id)",
                    minutes: 5,
                    kind: "考点",
                    title: "讲清：\(item.1.name)",
                    detail: "\(item.0) · \(item.1.chapterName)",
                    answer: "三句话自检：\n1. 定义是什么？\n2. 举一个会做的例子。\n3. 最容易错在哪里？"
                ))
            }
        }

        return tasks
    }

    static func doneIDs(store: LocalStore, day: String = LFDate.dayKey()) -> Set<String> {
        let raw = store.rawValue(forKey: doneKey) as? [String: Any]
        let list = (raw?[day] as? [Any])?.compactMap { $0 as? String } ?? []
        return Set(list)
    }

    static func toggleDone(_ id: String, store: LocalStore, day: String = LFDate.dayKey()) {
        var raw = store.rawValue(forKey: doneKey) as? [String: Any] ?? [:]
        var list = (raw[day] as? [Any])?.compactMap { $0 as? String } ?? []
        if let index = list.firstIndex(of: id) {
            list.remove(at: index)
        } else {
            list.append(id)
        }
        raw[day] = list
        // 只保留最近 60 天，避免存档无限增长。
        let cutoff = LFDate.dayKey(offset: -60)
        for key in raw.keys where key < cutoff {
            raw.removeValue(forKey: key)
        }
        store.setRawValue(raw, forKey: doneKey)
    }

    static func progress(store: LocalStore, day: String = LFDate.dayKey()) -> Int {
        doneIDs(store: store, day: day).count
    }

    private static func preview(_ text: String, limit: Int) -> String {
        let clean = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "（原题内容为空）" }
        return clean.count > limit ? String(clean.prefix(limit)) + "…" : clean
    }
}

struct FragmentQueuePage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var minutes = 1
    @State private var rotation = 0
    @State private var tasks: [FragmentTask] = []
    @State private var done: Set<String> = []
    @State private var expanded: Set<String> = []
    @State private var loaded = false

    private var visible: [FragmentTask] {
        tasks.filter { $0.minutes == minutes }
    }

    var body: some View {
        LSPage(no: "LF-03", en: "FRAGMENT",
               title: "碎片队列",
               subtitle: "1 / 3 / 5 分钟都能做完的一小口。",
               sideTop: "今日 \(done.count) 个",
               sideBottom: "\(visible.count) 条") {

            LFSegmented(items: [1, 3, 5],
                        title: { "\($0) 分钟" },
                        selection: $minutes)

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "QUEUE / 队列",
                                 tag: "\(done.count)/\(tasks.count) 今日完成")
                    LSProgressBar(value: tasks.isEmpty ? 0 : Double(done.count) / Double(tasks.count))
                    HStack(spacing: DS.Spacing.tight) {
                        Chip(text: "公式 \(tasks.filter { $0.kind == "公式" }.count)")
                        Chip(text: "单词 \(tasks.filter { $0.kind == "单词" }.count)")
                        Chip(text: "错题 \(tasks.filter { $0.kind == "错题" }.count)")
                        Chip(text: "考点 \(tasks.filter { $0.kind == "考点" }.count)")
                    }
                }
            }

            if visible.isEmpty {
                EmptyStateView(icon: "square.stack.3d.up",
                               title: "这一档暂时没有内容",
                               message: minutes == 5
                                   ? "5 分钟档读知识网格缓存；连上家里电脑同步一次考点后会自动出现。"
                                   : "先添加错题或在每日学习里积累单词。")
            } else {
                ForEach(visible) { task in
                    taskCard(task)
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    rotation += 1
                    tasks = FragmentQueueBuilder.build(store: store, rotation: rotation)
                } label: {
                    Text("换一批")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    tasks = FragmentQueueBuilder.build(store: store, rotation: rotation)
                    done = FragmentQueueBuilder.doneIDs(store: store)
                } label: {
                    Text("刷新进度")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("怎么用")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("排队打饭、等公交、课间两分钟，选一档点开。先自己在心里答，再展开核对；做完点「完成」，当天进度会累计。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear { loadIfNeeded() }
    }

    private func taskCard(_ task: FragmentTask) -> some View {
        let isDone = done.contains(task.id)
        let isOpen = expanded.contains(task.id)

        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Button {
                    if isOpen { expanded.remove(task.id) } else { expanded.insert(task.id) }
                } label: {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack(spacing: DS.Spacing.tight) {
                            Text(task.kind)
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.accent)
                                .padding(.horizontal, DS.Spacing.tight)
                                .padding(.vertical, DS.Spacing.xxs)
                                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.5),
                                                            lineWidth: 1))
                            Text("\(task.minutes) 分钟")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                            Spacer()
                            if isDone {
                                Text("已完成")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.success)
                            }
                        }
                        Text(task.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(isDone ? DS.Palette.text4 : DS.Palette.text1)
                            .strikethrough(isDone)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                        Text(task.detail)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isOpen {
                    Text(task.answer)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(4)
                        .padding(DS.Spacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3.opacity(0.35))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        if isOpen { expanded.remove(task.id) } else { expanded.insert(task.id) }
                    } label: {
                        Text(isOpen ? "收起" : "看答案")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        FragmentQueueBuilder.toggleDone(task.id, store: store)
                        done = FragmentQueueBuilder.doneIDs(store: store)
                    } label: {
                        Text(isDone ? "撤销完成" : "完成")
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(isDone ? DS.Palette.text4 : .white)
                            .padding(.horizontal, DS.Spacing.md)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(isDone ? DS.Palette.card3 : DS.Palette.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        tasks = FragmentQueueBuilder.build(store: store, rotation: 0)
        done = FragmentQueueBuilder.doneIDs(store: store)
    }
}