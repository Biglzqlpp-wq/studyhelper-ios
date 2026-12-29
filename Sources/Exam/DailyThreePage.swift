import SwiftUI

struct DailyThreePage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var session = DailyThreeStore()

    var body: some View {
        LSPage(no: "D3", en: "DAILY THREE",
               title: "每日三题",
               subtitle: "优先薄弱知识点，约 6 分钟。",
               sideTop: session.state?.subject ?? DailyThreeSupport.preferredSubject(store: store),
               sideBottom: session.state.map { "\($0.judgedCount)/\($0.questions.count)" } ?? "0/3") {

            if session.loading {
                loadingCard
            } else if let error = session.errorText, session.state == nil {
                errorCard(error)
            } else if let state = session.state, state.completed {
                summaryCard(state)
                subjectPicker(title: "再练一组")
            } else if let state = session.state, let question = state.current {
                progressCard(state)
                questionCard(question, state: state)
                actionCard(question, state: state)
            } else {
                startCard
                subjectPicker(title: "选择科目")
            }

            if !session.sourceLabel.isEmpty {
                Text(session.sourceLabel)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .task {
            session.prepare(store: store, sync: sync)
            await session.start()
        }
        .disabled(session.loading)
    }

    private var loadingCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.sm) {
                    ProgressView().tint(DS.Palette.accent)
                    Text("正在按薄弱点抽题")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                }
                Text("在线时使用 BKT / Elo 推荐；断网时自动读取本机缓存。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }

    private var startCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "TODAY / 最小练习", tag: "3 QUESTIONS")
                Text("每天只做三道，先把最薄弱的地方补起来。")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text("判分后立即看答案与解析；答错自动进错题本，并按间隔复习安排下次见面。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
                Button {
                    Task { await session.start() }
                } label: {
                    Text("开始今日三题").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "OFFLINE / 离线", tag: "RETRY")
                Text("暂时没能凑齐三题")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
                Button {
                    Task { await session.retry() }
                } label: {
                    Text("重新连接并抽题").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private func progressCard(_ state: DailyThreeState) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(spacing: DS.Spacing.sm) {
                HStack {
                    Text("\(state.subject) · 今日薄弱点")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Text("\(state.judgedCount)/\(state.questions.count)")
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.accent)
                }
                HStack(spacing: DS.Spacing.xs) {
                    ForEach(state.questions.indices, id: \.self) { index in
                        let done = state.results[state.questions[index].id] != nil
                        Rectangle()
                            .fill(done ? DS.Palette.accent : DS.Palette.raised)
                            .frame(height: 3)
                    }
                }
                Text(state.source)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func questionCard(_ question: DailyThreeQuestion, state: DailyThreeState) -> some View {
        let result = state.results[question.id]
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: "第 \(state.index + 1) 题", tint: DS.Palette.accent)
                    Chip(text: question.typeLabel)
                    Spacer(minLength: 0)
                    if let difficulty = question.difficulty, difficulty > 0 {
                        Text("难度 \(difficulty)/5")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }

                if !question.knowledge.isEmpty {
                    Text(question.knowledge.joined(separator: " · "))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.brass)
                }

                Text(question.stem)
                    .font(DS.Typography.body.weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                answerEditor(question)

                if let result {
                    resultCard(question, result: result)
                }
            }
        }
    }

    @ViewBuilder
    private func answerEditor(_ question: DailyThreeQuestion) -> some View {
        if question.type == "judge" {
            HStack(spacing: DS.Spacing.sm) {
                optionButton(DailyThreeOption(k: "对", v: "对"), question: question)
                optionButton(DailyThreeOption(k: "错", v: "错"), question: question)
            }
        } else if !question.options.isEmpty {
            VStack(spacing: DS.Spacing.tight) {
                ForEach(question.options) { option in
                    optionButton(option, question: question)
                }
                if question.type == "multiple" {
                    Text("多选题：可选多个选项，再点一次取消。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        } else {
            TextField("填写答案", text: answerBinding(question), axis: .vertical)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text1)
                .lineLimit(1...4)
                .padding(DS.Spacing.control)
                .studyPanel(DS.Palette.card3)
                .disabled(session.state?.results[question.id] != nil)
        }
    }

    private func optionButton(_ option: DailyThreeOption, question: DailyThreeQuestion) -> some View {
        let selected = session.isSelected(option, question: question)
        let judged = session.state?.results[question.id] != nil
        let label = option.k.isEmpty ? "·" : option.k.uppercased()
        return Button {
            session.selectOption(option, question: question)
        } label: {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                Text(label)
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(selected ? .white : DS.Palette.text3)
                    .frame(width: 21, height: 21)
                    .background(selected ? DS.Palette.accent : .clear)
                    .overlay(Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1))
                Text(option.v)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, DS.Spacing.sm)
            .padding(.horizontal, DS.Spacing.sm)
            .background(selected ? DS.Palette.accentSoft : .clear)
            .overlay(Rectangle().stroke(selected ? DS.Palette.accent.opacity(0.45) : DS.Palette.separator, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(judged)
        .opacity(judged ? 0.62 : 1)
    }

    private func resultCard(_ question: DailyThreeQuestion, result: DailyThreeResult) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
            HStack(spacing: DS.Spacing.tight) {
                Image(systemName: result.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(result.correct ? DS.Palette.success : DS.Palette.danger)
                Text(result.correct ? "答对了" : "这题需要补一下")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(result.correct ? DS.Palette.success : DS.Palette.danger)
                Spacer()
                if !result.correct {
                    Text("已入错题本")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
            Text("你的答案：\(result.given.isEmpty ? "未作答" : result.given)")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
            Text("正确答案：\(question.answer)")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.success)
            if !question.analysis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(question.analysis)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
            } else {
                Text(result.correct
                     ? "题库暂未提供解析；这次判断已记入学习模型。"
                     : "题库暂未提供解析；已加入错题本，明天按间隔复习再见。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
        .padding(.top, DS.Spacing.xxs)
    }

    private func actionCard(_ question: DailyThreeQuestion, state: DailyThreeState) -> some View {
        let judged = state.results[question.id] != nil
        let answered = !(state.answers[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return DSCard(padding: DS.Spacing.md) {
            if let error = session.errorText {
                Text(error)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.warning)
            }
            Button {
                Task {
                    if judged {
                        session.advance()
                    } else {
                        await session.judgeCurrent()
                    }
                }
            } label: {
                HStack {
                    Text(judged
                         ? (state.index == state.questions.count - 1 ? "查看今日总结" : "下一题")
                         : "确认并看解析")
                    Spacer()
                    Text(judged ? "NEXT" : "JUDGE")
                        .font(DS.Typography.tag)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
            .opacity(answered || judged ? 1 : 0.42)
            .disabled(!answered && !judged)
        }
    }

    private func summaryCard(_ state: DailyThreeState) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "COMPLETE / 今日完成", tag: state.subject)
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.tight) {
                    Text("\(state.correctCount)")
                        .font(DS.Typography.numericLarge)
                        .foregroundStyle(DS.Palette.accent)
                    Text("/ \(state.questions.count)")
                        .font(DS.Typography.numeric)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Text(state.correctCount == state.questions.count ? "全对，收工。" : "错题已安排复习。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }

                ForEach(state.questions.indices, id: \.self) { index in
                    let question = state.questions[index]
                    let result = state.results[question.id]
                    HStack(alignment: .top, spacing: DS.Spacing.sm) {
                        Image(systemName: result?.correct == true ? "checkmark" : "xmark")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(result?.correct == true ? DS.Palette.success : DS.Palette.danger)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("\(index + 1). \(question.pointLabel)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                            Text(String(question.stem.prefix(42)))
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, DS.Spacing.xs)
                }
            }
        }
    }

    private func subjectPicker(title: String) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(title)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(DailyThreeSupport.subjectOrder, id: \.self) { subject in
                            let selected = (session.state?.subject ?? DailyThreeSupport.preferredSubject(store: store)) == subject
                            Button {
                                Task { await session.restart(subject: subject) }
                            } label: {
                                Text(subject)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(selected ? .white : DS.Palette.text3)
                                    .padding(.horizontal, DS.Spacing.control)
                                    .padding(.vertical, DS.Spacing.tight)
                                    .background(selected ? DS.Palette.accent : DS.Palette.card3)
                                    .overlay(Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func answerBinding(_ question: DailyThreeQuestion) -> Binding<String> {
        Binding(get: {
            session.state?.answers[question.id] ?? ""
        }, set: { value in
            session.updateAnswer(value, questionID: question.id)
        })
    }
}
