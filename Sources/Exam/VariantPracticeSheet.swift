import SwiftUI

/// 错题 → 同类变式题 → 二次复盘。
/// 题目只从现有题库里按考点挑，判分按题库答案比对，不生成新题。
struct VariantPracticeSheet: View {
    let record: ExamMistakeRecord

    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session: VariantPracticeStore

    @State private var choice: String = ""
    @State private var textAnswer = ""

    init(record: ExamMistakeRecord) {
        self.record = record
        _session = StateObject(wrappedValue: VariantPracticeStore(record: record, store: nil, client: nil))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    headerCard
                    if session.loading {
                        loadingCard
                    } else if let error = session.errorText {
                        errorCard(error)
                    } else if session.finished {
                        finishedCard
                    } else if let question = session.current {
                        questionCard(question)
                        if let result = session.stepResult {
                            resultCard(result)
                        } else {
                            submitCard(question)
                        }
                    } else {
                        errorCard("没有找到可用的变式题。")
                    }
                }
                .padding(DS.Layout.gutter)
            }
            .background(LSBackground())
            .navigationTitle("变式二刷")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .task {
            session.configure(store: store, client: await sync.activeClient())
            await session.load()
        }
        .onChange(of: session.round) { _, _ in
            choice = ""
            textAnswer = ""
        }
    }

    private var headerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                LSCardHeader(kicker: "LOOP / 错因闭环", tag: "\(min(session.round + 1, session.totalRounds))/\(session.totalRounds)")
                Text(record.stem)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineLimit(3)
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: record.subjectText, tint: DS.Palette.subject(record.subjectText))
                    Chip(text: record.pointText)
                    Chip(text: MistakeReasonTag.resolve(record.reasonTag).title,
                         tint: MistakeReasonTag.resolve(record.reasonTag).color)
                }
                Text("第 1 轮做同考点变式，第 2 轮再复盘一次；两次结果都会推进这道错题的复习间隔。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
            }
        }
    }

    private var loadingCard: some View {
        DSCard {
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().tint(DS.Palette.accent)
                Text("正在从本地题库找同考点变式题…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
    }

    private func errorCard(_ text: String) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(text)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.warning)
                    .lineSpacing(2)
                Text("提示：变式题只用现有题库，不生成新题。联网打开一次错题本或本题库考点后，题目会缓存到本机。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
            }
        }
    }

    private func questionCard(_ question: VariantQuestion) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "VARIANT / 变式题", tag: ExamMistakeRecord.typeLabel(question.type))
                Text(question.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(4)
                ForEach(question.options, id: \.k) { option in
                    Button {
                        toggle(option.k, question: question)
                    } label: {
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Text(option.k.uppercased())
                                .font(DS.Typography.micro.monospaced().weight(.semibold))
                                .foregroundStyle(isSelected(option.k) ? DS.Palette.accent : DS.Palette.text4)
                                .frame(width: 16, alignment: .leading)
                            Text(option.v)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(2)
                            Spacer(minLength: 0)
                        }
                        .padding(DS.Spacing.sm)
                        .background(isSelected(option.k) ? DS.Palette.accentSoft : DS.Palette.card3)
                        .overlay {
                            Rectangle().stroke(isSelected(option.k) ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                               lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if question.type == "fill" || question.type == "solve" || question.type == "solution" {
                    TextField("写下你的答案", text: $textAnswer, axis: .vertical)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2...6)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                }
            }
        }
    }

    private func submitCard(_ question: VariantQuestion) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Button {
                    session.submit(question.isObjective ? choice : textAnswer)
                } label: {
                    Text("提交这一轮").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled((question.isObjective ? choice : textAnswer).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text("先独立通过原题。本轮同考点变式答对后，至少隔 24 小时再复测。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func resultCard(_ result: VariantPracticeStore.StepResult) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: result.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(result.correct ? DS.Palette.success : DS.Palette.danger)
                    Text(result.correct ? "这一轮做对了" : "这一轮又错了")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                }
                Text("你的答案：\(result.given.isEmpty ? "未作答" : result.given)")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                Text("参考答案：\(result.expected)")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.success)
                if !result.analysis.isEmpty {
                    Text(result.analysis)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
                Button {
                    session.nextRound()
                } label: {
                    Text(session.round + 1 < session.totalRounds ? "进入二次复盘" : "查看复盘结果")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private var finishedCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "DONE / 二次复盘完成", tag: "\(session.correctRounds)/\(session.totalRounds)")
                Text(session.correctRounds == session.totalRounds
                     ? "两轮变式都做对，复习间隔已按规则拉长；到期后再回来做一次。"
                     : "至少有一轮没做对，这道错题已退回明日复习；建议先按错因建议补一遍再二刷。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Text("错因建议：\(MistakeReasonTag.resolve(record.reasonTag).advice)")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(2)
                Button {
                    dismiss()
                } label: {
                    Text("完成").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private func toggle(_ key: String, question: VariantQuestion) {
        guard !key.isEmpty else { return }
        if question.type == "multiple" {
            var set = Set(choice.uppercased().filter { $0.isLetter })
            let letter = Character(key.uppercased())
            if set.contains(letter) { set.remove(letter) } else { set.insert(letter) }
            choice = set.sorted().map(String.init).joined()
        } else {
            choice = choice == key ? "" : key
        }
    }

    private func isSelected(_ key: String) -> Bool {
        choice.uppercased().contains(key.uppercased())
    }
}
