import SwiftUI

// MARK: - 2 错题思路快闪
//
// 手机端只给题干，逼自己先想「第一步」：
// 想出来点「手动归档」，卡壳就写进 `ios.mistake.flash.v1`，
// 标好下一个周末，电脑端读到同一份主存档后集中重做。
// 不复述答案、不看解析，避免把「看懂了」当成「会做了」。

struct MistakeBackflowEntry: Codable, Identifiable, Hashable {
    var id: String
    var subject: String
    var point: String
    var stem: String
    var markedAt: String
    var dueDay: String
    var resolved: Bool = false

    var dueText: String {
        dueDay.isEmpty ? "下个周末" : String(dueDay.suffix(5)).replacingOccurrences(of: "-", with: " / ")
    }
}

@MainActor
enum MistakeFlashStore {
    static let key = "ios.mistake.flash.v1"

    static func entries(store: LocalStore) -> [MistakeBackflowEntry] {
        LFStorage.value([MistakeBackflowEntry].self, key: key, store: store) ?? []
    }

    static func save(_ rows: [MistakeBackflowEntry], store: LocalStore) {
        LFStorage.save(Array(rows.prefix(200)), key: key, store: store)
    }

    @discardableResult
    static func markStuck(_ record: ExamMistakeRecord, store: LocalStore) -> MistakeBackflowEntry {
        var rows = entries(store: store)
        let due = FragmentDay.key(FragmentDay.upcomingWeekendStart())
        if let index = rows.firstIndex(where: { $0.id == record.id }) {
            rows[index].stem = record.stem
            rows[index].subject = record.subjectText
            rows[index].point = record.pointText
            rows[index].markedAt = TaskDate.stampFormatter.string(from: Date())
            rows[index].dueDay = due
            rows[index].resolved = false
            save(rows, store: store)
            return rows[index]
        }
        let entry = MistakeBackflowEntry(id: record.id,
                                         subject: record.subjectText,
                                         point: record.pointText,
                                         stem: record.stem,
                                         markedAt: TaskDate.stampFormatter.string(from: Date()),
                                         dueDay: due,
                                         resolved: false)
        rows.insert(entry, at: 0)
        save(rows, store: store)
        return entry
    }

    static func resolve(id: String, store: LocalStore) {
        var rows = entries(store: store)
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].resolved = true
        save(rows, store: store)
    }

    static func resolveAll(store: LocalStore) {
        var rows = entries(store: store)
        for index in rows.indices { rows[index].resolved = true }
        save(rows, store: store)
    }

    static func pending(store: LocalStore) -> [MistakeBackflowEntry] {
        entries(store: store).filter { !$0.resolved }
    }
}

struct MistakeFlashPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var records: [ExamMistakeRecord] = []
    @State private var index = 0
    @State private var subject = ""
    @State private var showHint = false
    @State private var backflow: [MistakeBackflowEntry] = []

    private var subjects: [String] {
        Array(Set(ExamMistakeStore.records(from: store)
            .filter { !$0.mastered && !$0.stem.isEmpty }
            .map(\.subjectText))).sorted()
    }

    private var current: ExamMistakeRecord? {
        records.indices.contains(index) ? records[index] : nil
    }

    private var pendingBackflow: [MistakeBackflowEntry] {
        backflow.filter { !$0.resolved }
    }

    var body: some View {
        LSPage(no: "FR-02", en: "FLASH",
               title: "错题思路快闪",
               subtitle: "手机只看题干，先想第一步；卡壳就回流到电脑端周末重做。",
               sideTop: "\(records.count) 题",
               sideBottom: "回流 \(pendingBackflow.count)") {

            introCard

            if !subjects.isEmpty {
                subjectFilter
            }

            if let record = current {
                flashCard(record)
                actionCard(record)
            } else {
                EmptyStateView(icon: "bolt.badge.clock",
                               title: "没有待闪的错题",
                               message: "错题本里的未掌握题会自动出现在这里；手动归档不计入独立复做证据。")
            }

            if !backflow.isEmpty {
                backflowCard
            }
        }
        .onAppear(perform: reload)
    }

    private var introCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                LSCardHeader(kicker: "RULE / 只看题干", tag: "NO ANSWER")
                Text("每题只显示题干与科目。先在心里过一遍：数学先想辅助线怎么作，物理先想动量还是能量守恒，文科先定设问角度。想出来点「手动归档」；卡住点「卡壳」，题会标到下一个周末，电脑端重做。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
            }
        }
    }

    private var subjectFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                subjectChip("全部", value: "")
                ForEach(subjects, id: \.self) { item in
                    subjectChip(item, value: item)
                }
            }
        }
    }

    private func subjectChip(_ title: String, value: String) -> some View {
        let active = subject == value
        return Button {
            subject = value
            reload()
        } label: {
            Text(title)
                .font(DS.Typography.micro.weight(.medium))
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.tight)
                .background {
                    Rectangle().fill(active ? DS.Palette.accentSoft : DS.Palette.card3)
                }
                .overlay {
                    Rectangle().stroke(active ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func flashCard(_ record: ExamMistakeRecord) -> some View {
        let stuck = pendingBackflow.contains { $0.id == record.id }
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: record.subjectText, tint: DS.Palette.accent)
                    Chip(text: record.typeText)
                    Spacer()
                    Text("\(index + 1)/\(records.count)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }

                Text(record.stem)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(5)
                    .textSelection(.enabled)

                HStack(spacing: DS.Spacing.tight) {
                    Text(record.pointText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    if record.repeatCount > 1 {
                        Text("错 \(record.repeatCount) 次")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                    Spacer()
                    if stuck {
                        Text("已在周末清单")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }

                if showHint {
                    Text(MistakeFlashHint.firstStep(for: record))
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(4)
                        .padding(DS.Spacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3.opacity(0.35))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }
        }
    }

    private func actionCard(_ record: ExamMistakeRecord) -> some View {
        VStack(spacing: DS.Spacing.sm) {
            Button {
                showHint.toggle()
            } label: {
                Text(showHint ? "收起第一步提示" : "想不出来？看第一步提示").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    markMastered(record)
                } label: {
                    Label("手动归档", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))

                Button {
                    markStuck(record)
                } label: {
                    Label("卡壳，回流电脑", systemImage: "arrow.uturn.backward.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .danger))
            }
        }
    }

    private var backflowCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    LSCardHeader(kicker: "WEEKEND / 周末回流", tag: "\(pendingBackflow.count) 题")
                    Spacer()
                    if !pendingBackflow.isEmpty {
                        Button {
                            MistakeFlashStore.resolveAll(store: store)
                            backflow = MistakeFlashStore.entries(store: store)
                        } label: {
                            Text("全部标为已处理")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(backflow.prefix(8)) { entry in
                    HStack(alignment: .top, spacing: DS.Spacing.sm) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("\(entry.subject) · \(entry.point)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.accent)
                            Text(preview(entry.stem))
                                .font(DS.Typography.small)
                                .foregroundStyle(entry.resolved ? DS.Palette.text5 : DS.Palette.text2)
                                .lineLimit(2)
                            Text("\(entry.resolved ? "已处理" : "待电脑端重做") · 周末 \(entry.dueText)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        Spacer(minLength: 4)
                        if !entry.resolved {
                            Button {
                                MistakeFlashStore.resolve(id: entry.id, store: store)
                                backflow = MistakeFlashStore.entries(store: store)
                            } label: {
                                Text("已处理")
                                    .font(DS.Typography.micro.weight(.semibold))
                                    .foregroundStyle(DS.Palette.text3)
                                    .padding(.horizontal, DS.Spacing.sm)
                                    .padding(.vertical, DS.Spacing.tight)
                                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, DS.Spacing.tight)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }

                Text("回流记录同步在主存档 `\(MistakeFlashStore.key)`，电脑端按周末清单集中处理；手机端不会重复显示答案。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 数据

    private func reload() {
        let all = ExamMistakeStore.records(from: store)
            .filter { !$0.mastered && !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let filtered = subject.isEmpty ? all : all.filter { $0.subjectText == subject }
        records = filtered.sorted { left, right in
            if left.isDue() != right.isDue() { return left.isDue() }
            return left.lastWrongAt > right.lastWrongAt
        }
        if index >= records.count { index = max(0, records.count - 1) }
        showHint = false
        backflow = MistakeFlashStore.entries(store: store)
    }

    private func markMastered(_ record: ExamMistakeRecord) {
        ExamMistakeStore.setMastered(true, id: record.id, in: store)
        if let pending = backflow.firstIndex(where: { $0.id == record.id && !$0.resolved }) {
            backflow[pending].resolved = true
            MistakeFlashStore.save(backflow, store: store)
        }
        let next = records.count > 1 ? min(index, records.count - 2) : 0
        reload()
        index = min(next, max(0, records.count - 1))
    }

    private func markStuck(_ record: ExamMistakeRecord) {
        _ = MistakeFlashStore.markStuck(record, store: store)
        backflow = MistakeFlashStore.entries(store: store)
        guard !records.isEmpty else { return }
        index = (index + 1) % records.count
        showHint = false
    }

    private func preview(_ text: String) -> String {
        let clean = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 80 else { return clean }
        return String(clean.prefix(80)) + "…"
    }
}

enum MistakeFlashHint {
    static func firstStep(for record: ExamMistakeRecord) -> String {
        let subject = record.subjectText
        let point = record.pointText
        var base: String
        switch subject {
        case "数学":
            base = "先画草图，标出已知与所求；判断要不要作辅助线、建系或设元。"
        case "物理":
            base = "先判断物理过程：动量守恒、能量守恒，还是牛顿运动定律；先把受力图画出来。"
        case "化学":
            base = "先定反应类型与守恒关系（质量 / 电荷 / 电子），再写方程式或守恒式。"
        case "生物":
            base = "先定考查概念与题干限定词，再回忆教材原话和过程图。"
        case "语文":
            base = "先定题型（概括 / 赏析 / 作用 / 探究），再按答题结构列点。"
        case "英语":
            base = "先定题型（细节 / 主旨 / 推断 / 词义），回原文找同义替换。"
        case "地理":
            base = "先定设问角度（原因 / 影响 / 措施），再调用区域特征与要素关系。"
        case "历史":
            base = "先定时空与设问角度（背景 / 内容 / 影响），再按史实列点。"
        case "政治":
            base = "先定主体与设问角度（为什么 / 怎么办 / 意义），再写教材术语。"
        default:
            base = "先把题干拆成「已知—所求—限制条件」，再想第一步落在哪个知识点。"
        }
        if !point.isEmpty, point != "未归类" {
            base += "\n考点：\(point)。"
        }
        base += "\n只动第一步，不要急着算完或写完整答案。"
        return base
    }
}
