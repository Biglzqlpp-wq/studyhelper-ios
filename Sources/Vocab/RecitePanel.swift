import SwiftUI

// MARK: - 每日背诵（语文篇目 + 英语范文）

/// 与英语单词同页的「每日背诵」区域。
///
/// 语文篇目按日期稳定轮换，只从已选篇目里取；英语范文由用户录入后常驻清单。
/// 默写题全部是高考情景默写口径，判分只看句子，标点不参与比对。
struct RecitePanel: View {
    @Binding var recite: ReciteStore

    @State private var activeSheet: ReciteSheet?

    private enum ReciteSheet: Identifiable {
        case picker
        case essayEditor
        case passage(RecitePassage)
        case essay(ReciteEssay)

        var id: String {
            switch self {
            case .picker: return "picker"
            case .essayEditor: return "essayEditor"
            case .passage(let passage): return "p:\(passage.id)"
            case .essay(let essay): return "e:\(essay.id)"
            }
        }
    }

    private var today: String { VocabDate.key() }
    private var passages: [RecitePassage] { recite.dailyPassages(today: today) }
    private var totalCount: Int { passages.count + recite.essays.count }
    private var doneCount: Int {
        passages.filter { recite.isDone("p:\($0.id)", today: today) }.count
            + recite.essays.filter { recite.isDone("e:\($0.id)", today: today) }.count
    }
    private var stats: (right: Int, total: Int) { recite.quizStats() }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSStatStrip(items: [
                .init(value: "\(passages.count)", label: "今日篇目", hot: true),
                .init(value: "\(recite.essays.count)", label: "英语范文"),
                .init(value: "\(doneCount)/\(totalCount)", label: "今日完成", hot: doneCount == totalCount && totalCount > 0),
                .init(value: stats.total == 0 ? "—" : "\(Int(Double(stats.right) / Double(stats.total) * 100))%", label: "默写正确率")
            ])

            todayCard

            LSSection(index: "01", title: "默写四步法", trailing: "不会背也能上手")
            methodCard

            LSSection(index: "02", title: "篇目选择", trailing: "已选 \(recite.selected.count) 篇")
            pickerCard

            LSSection(index: "03", title: "英语范文", trailing: "\(recite.essays.count) 篇")
            essayCard

            Text("情景默写按高考题型给出情境，答案只比对句子本身；标点、空格与全半角不影响判定。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.top, 2)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                RecitePickerSheet(selected: $recite.selected)
            case .essayEditor:
                EssayEditorSheet { title, text in
                    recite.essays.append(ReciteEssay(id: UUID().uuidString,
                                                     title: title,
                                                     text: text,
                                                     createdAt: VocabDate.key()))
                }
            case .passage(let passage):
                RecitePassageDetail(passage: passage, quiz: $recite.quiz)
            case .essay(let essay):
                EssayDetailSheet(essay: essay, recite: $recite)
            }
        }
    }

    // MARK: - 今日清单

    private var todayCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "TODAY / 今日背诵", tag: totalCount == 0 ? "待选择" : "\(doneCount)/\(totalCount)")

                if totalCount == 0 {
                    Text("还没有可背的内容")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Text("先在下面选几篇语文篇目，或者录入一篇英语范文。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                    Button {
                        activeSheet = .picker
                    } label: {
                        Text("选择篇目").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                } else {
                    ForEach(passages) { passage in
                        passageRow(passage)
                        Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
                    }
                    ForEach(recite.essays) { essay in
                        essayRow(essay)
                        Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
                    }

                    LSProgressBar(value: totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount))
                        .padding(.top, 2)
                }
            }
        }
    }

    private func passageRow(_ passage: RecitePassage) -> some View {
        HStack(spacing: 10) {
            Button {
                recite.toggleDone("p:\(passage.id)", today: today)
            } label: {
                Image(systemName: recite.isDone("p:\(passage.id)", today: today) ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(recite.isDone("p:\(passage.id)", today: today) ? DS.Palette.success : DS.Palette.text4)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(passage.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.text1)
                Text("\(passage.subtitle) · \(passage.questions.count) 道情景默写")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.Palette.text5)
            }

            Spacer(minLength: 0)

            Button {
                activeSheet = .passage(passage)
            } label: {
                Text("背诵 / 默写")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 7)
    }

    private func essayRow(_ essay: ReciteEssay) -> some View {
        HStack(spacing: 10) {
            Button {
                recite.toggleDone("e:\(essay.id)", today: today)
            } label: {
                Image(systemName: recite.isDone("e:\(essay.id)", today: today) ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(recite.isDone("e:\(essay.id)", today: today) ? DS.Palette.success : DS.Palette.text4)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(essay.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.text1)
                Text("英语范文 · \(essay.createdAt)")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(DS.Palette.text5)
            }

            Spacer(minLength: 0)

            Button {
                activeSheet = .essay(essay)
            } label: {
                Text("查看 / 朗读")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DS.Palette.brass)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 7)
    }

    // MARK: - 方法卡

    private var methodCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                methodStep("1", "读准", "看注释和易错字，先出声读三遍；不确定的字当场查，别把错字背进去。")
                methodStep("2", "分层", "先记每段第一句和结构线索，再往每层里填句子；长文按“段—层—句”拆。")
                methodStep("3", "情景默写", "看情境题写对应句子，写完点对照；错一次就把那句单独抄三遍。")
                methodStep("4", "整篇默写", "只留标题，限时写全文；标点可以先不管，字必须写对。")
            }
        }
    }

    private func methodStep(_ index: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(index)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(DS.Palette.accent)
                .frame(width: 20, height: 20)
                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.45), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.Palette.text2)
                Text(text)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 篇目选择

    private var pickerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                if recite.selected.isEmpty {
                    Text("还没有选篇目。先选 2–3 篇，系统会按天轮换。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        ForEach(selectedPassages) { passage in
                            Button {
                                activeSheet = .passage(passage)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(passage.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(DS.Palette.text2)
                                        .lineLimit(1)
                                    Text(passage.author)
                                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                                        .foregroundStyle(DS.Palette.text5)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        activeSheet = .picker
                    } label: {
                        Text("调整篇目").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                HStack {
                    Text("每天背几篇")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Button { recite.dailyCount = max(1, recite.dailyCount - 1) } label: {
                        Text("−").frame(width: 34)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(recite.dailyCount <= 1)

                    Text("\(recite.dailyCount)")
                        .font(DS.Typography.numeric)
                        .foregroundStyle(DS.Palette.text1)
                        .frame(minWidth: 28)

                    Button { recite.dailyCount = min(6, recite.dailyCount + 1) } label: {
                        Text("+").frame(width: 34)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(recite.dailyCount >= 6)
                }
                .padding(.top, 2)
            }
        }
    }

    private var selectedPassages: [RecitePassage] {
        ReciteLibrary.passages.filter { recite.selected.contains($0.id) }
    }

    // MARK: - 英语范文

    private var essayCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                if recite.essays.isEmpty {
                    Text("英语范文任务：把老师要求背的范文粘进来，保存后自动进入每日背诵清单。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(recite.essays) { essay in
                        HStack(spacing: 9) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(essay.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(1)
                                Text("\(essay.text.count) 字符 · 录入于 \(essay.createdAt)")
                                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 0)
                            Button {
                                SpeechPlayer.shared.speak(essay.text, style: .sentence)
                            } label: {
                                Image(systemName: "speaker.wave.2")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DS.Palette.text3)
                                    .frame(width: 30, height: 30)
                                    .background(DS.Palette.card3)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            Button {
                                recite.essays.removeAll { $0.id == essay.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(DS.Palette.danger.opacity(0.85))
                                    .frame(width: 30, height: 30)
                                    .background(DS.Palette.card3)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 3)
                    }
                }

                Button {
                    activeSheet = .essayEditor
                } label: {
                    Text("录入英语范文").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }
}

// MARK: - 篇目选择页

private struct RecitePickerSheet: View {
    @Binding var selected: Set<String>
    @Environment(\.dismiss) private var dismiss

    private let categories = ["文", "赋", "诗", "词", "曲"]

    var body: some View {
        LSPage(no: "20", en: "SELECT", title: "选择必备篇目",
               subtitle: "按高考必背范围整理，选中的篇目会按天轮换。",
               sideTop: "\(selected.count) 篇",
               sideBottom: "\(ReciteLibrary.passages.count) 篇可选") {
            HStack(spacing: 8) {
                Button {
                    selected = Set(ReciteLibrary.passages.map(\.id))
                } label: {
                    Text("全选").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    selected.removeAll()
                } label: {
                    Text("清空").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            ForEach(categories, id: \.self) { category in
                let list = ReciteLibrary.passages.filter { $0.category == category }
                if !list.isEmpty {
                    LSSection(index: "·", title: category, trailing: "\(list.count) 篇")
                    DSCard {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(list) { passage in
                                Button {
                                    if selected.contains(passage.id) {
                                        selected.remove(passage.id)
                                    } else {
                                        selected.insert(passage.id)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: selected.contains(passage.id) ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 15))
                                            .foregroundStyle(selected.contains(passage.id) ? DS.Palette.accent : DS.Palette.text4)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(passage.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(DS.Palette.text1)
                                            Text("\(passage.subtitle) · \(passage.questions.count) 道情景默写")
                                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                                .foregroundStyle(DS.Palette.text5)
                                        }
                                        Spacer(minLength: 0)
                                        Text(category)
                                            .font(DS.Typography.label)
                                            .foregroundStyle(DS.Palette.text5)
                                    }
                                    .contentShape(Rectangle())
                                    .padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                                if let last = list.last, passage.id != last.id {
                                    Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
                                }
                            }
                        }
                    }
                }
            }

            Button {
                dismiss()
            } label: {
                Text("完成 · 已选 \(selected.count) 篇").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}

// MARK: - 篇目详情 / 背诵 / 默写

private struct RecitePassageDetail: View {
    let passage: RecitePassage
    @Binding var quiz: [String: String]

    @Environment(\.dismiss) private var dismiss
    @State private var answers: [String: String] = [:]
    @State private var verdicts: [String: ReciteVerdict] = [:]
    @State private var showText = false

    var body: some View {
        LSPage(no: "R", en: "RECITE", title: passage.title,
               subtitle: passage.subtitle,
               sideTop: passage.category,
               sideBottom: "\(passage.questions.count) 题") {
            HStack(spacing: 8) {
                Button {
                    SpeechPlayer.shared.speak(passage.text, language: "zh-CN", style: .passage)
                } label: {
                    Text("朗读全文").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    showText.toggle()
                } label: {
                    Text(showText ? "隐藏原文" : "看原文").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            LSSection(index: "01", title: "怎么背", trailing: "结构线索")
            DSCard {
                VStack(alignment: .leading, spacing: 9) {
                    Text(passage.guide.structure)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(passage.guide.steps.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 18, height: 18)
                                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.4), lineWidth: 1))
                            Text(passage.guide.steps[index])
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            LSSection(index: "02", title: "易错字", trailing: "默写前先看一遍")
            DSCard {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(passage.guide.errors, id: \.self) { item in
                        Text(item)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.Palette.brass)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }

            if showText {
                LSSection(index: "03", title: "原文", trailing: "先自己背，再对照")
                DSCard {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(passage.paragraphs.indices, id: \.self) { index in
                            Text(passage.paragraphs[index])
                                .font(.system(size: 13, weight: .regular, design: .serif))
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(6)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            LSSection(index: "04", title: "情景默写", trailing: "\(passage.questions.count) 题")
            ForEach(passage.questions) { question in
                questionCard(question)
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .onAppear {
            for (key, value) in quiz {
                if let verdict = ReciteVerdict(rawValue: value) { verdicts[key] = verdict }
            }
        }
    }

    private func questionCard(_ question: ReciteQuestion) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(question.prompt)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                if !question.hint.isEmpty {
                    Text("提示：\(question.hint)")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(DS.Palette.text5)
                }

                TextField("写出对应句子…", text: Binding(
                    get: { answers[question.id] ?? "" },
                    set: { answers[question.id] = $0 }
                ), axis: .vertical)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(DS.Palette.text1)
                .lineLimit(2...4)
                .padding(9)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                HStack(spacing: 8) {
                    Button {
                        let input = answers[question.id] ?? ""
                        let verdict = ReciteGrader.grade(input, answer: question.answer)
                        verdicts[question.id] = verdict
                        quiz[question.id] = verdict.rawValue
                    } label: {
                        Text("对照答案").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    if let verdict = verdicts[question.id] {
                        Chip(text: verdict.title, tint: tint(for: verdict))
                    }
                }

                if verdicts[question.id] != nil {
                    Text("标准答案：\(question.answer)")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if verdicts[question.id] != .right {
                        Text("逐句对照，错字单独抄三遍，再回到情景题重写一次。")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(DS.Palette.text5)
                    } else {
                        Text("这句可以过了，继续下一题。")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(DS.Palette.success.opacity(0.8))
                    }
                }
            }
        }
    }

    private func tint(for verdict: ReciteVerdict) -> Color {
        switch verdict {
        case .right: return DS.Palette.success
        case .close: return DS.Palette.warning
        case .wrong: return DS.Palette.danger
        }
    }
}

// MARK: - 录入范文

private struct EssayEditorSheet: View {
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        LSPage(no: "E", en: "ESSAY", title: "录入英语范文",
               subtitle: "保存后自动加入每日背诵清单，可用系统语音朗读。",
               sideTop: "EN",
               sideBottom: "\(text.count) 字符") {
            TextField("标题，如：Unit 3 范文 / 高考应用文", text: $title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DS.Palette.text1)
                .padding(10)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            TextEditor(text: $text)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(DS.Palette.text1)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 260)
                .padding(8)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            Button {
                onSave(title.trimmingCharacters(in: .whitespacesAndNewlines),
                       text.trimmingCharacters(in: .whitespacesAndNewlines))
                dismiss()
            } label: {
                Text("保存并加入每日背诵").frame(maxWidth: .infinity)
            }
            .buttonStyle(canSave ? LSButtonStyle() : LSButtonStyle(kind: .dark))
            .disabled(!canSave)
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}

// MARK: - 范文详情

private struct EssayDetailSheet: View {
    let essay: ReciteEssay
    @Binding var recite: ReciteStore

    @Environment(\.dismiss) private var dismiss

    private var isDone: Bool { recite.isDone("e:\(essay.id)") }

    var body: some View {
        LSPage(no: "E", en: "ESSAY", title: essay.title,
               subtitle: "英语范文 · 录入于 \(essay.createdAt)",
               sideTop: "EN",
               sideBottom: isDone ? "今日已完成" : "待背") {
            HStack(spacing: 8) {
                Button {
                    SpeechPlayer.shared.speak(essay.text, style: .sentence)
                } label: {
                    Text("朗读范文").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    recite.toggleDone("e:\(essay.id)")
                } label: {
                    Text(isDone ? "取消今日完成" : "标记今日完成").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: isDone ? .ghost : .primary))
            }

            DSCard {
                Text(essay.text)
                    .font(.system(size: 13, weight: .regular, design: .serif))
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                recite.essays.removeAll { $0.id == essay.id }
                dismiss()
            } label: {
                Text("删除这篇范文").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .danger))
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}
