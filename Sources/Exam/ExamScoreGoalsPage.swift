import SwiftUI

/// 各科目标分：之后成绩曲线直接读取，不需要重新推算。
struct ExamScoreGoalsPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var values: [String: String] = [:]
    @State private var saved = false
    @State private var errorText: String?

    var body: some View {
        LSPage(no: "EX", en: "SCORE GOALS", title: "成绩目标",
               subtitle: "给每个科目设一条目标线，成绩曲线会一起画出来。",
               sideTop: "TARGET", sideBottom: "\(activeCount)") {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "TARGET / 目标分", tag: "\(activeCount) 科")
                    Text("例如英语先定 135。留空表示暂时不显示目标线；分数不能超过该科满分。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)

                    ForEach(ExamScoreGoals.subjectOrder, id: \.self) { subject in
                        HStack(spacing: DS.Spacing.control) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(subject)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                Text("满分 \(ExamScoreGoals.fullMarks[subject] ?? 150)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            .frame(width: 70, alignment: .leading)

                            TextField("目标分", text: binding(for: subject))
                                .font(DS.Typography.body.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.accent)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.card3.opacity(0.5))
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                .frame(width: 88)
                        }
                    }
                }
            }

            Button {
                save()
            } label: {
                Text(saved ? "已保存" : "保存目标分")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            if let errorText {
                Text(errorText)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("目标分随学习存档同步；换账号后会读取该账号自己的设置。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineSpacing(2)
        }
        .onAppear(perform: reload)
        .onChange(of: values) { _, _ in
            saved = false
            errorText = nil
        }
    }

    private var activeCount: Int {
        values.values.compactMap(Int.init).filter { $0 > 0 }.count
    }

    private func binding(for subject: String) -> Binding<String> {
        Binding(
            get: { values[subject] ?? "" },
            set: { values[subject] = $0.filter { $0.isNumber } }
        )
    }

    private func reload() {
        let goals = ExamScoreGoals.goals(from: store.rawValue(forKey: ExamScoreGoals.key))
        values = Dictionary(uniqueKeysWithValues: goals.map { ($0.key, String($0.value)) })
    }

    private func save() {
        var goals: [String: Int] = [:]
        for subject in ExamScoreGoals.subjectOrder {
            guard let score = Int(values[subject] ?? ""), score > 0 else { continue }
            let full = ExamScoreGoals.fullMarks[subject] ?? 150
            guard score <= full else {
                errorText = "\(subject)满分是 \(full) 分，目标分不能超过满分。"
                return
            }
            goals[subject] = score
        }
        errorText = nil
        ExamScoreGoals.setGoals(goals, in: store)
        saved = true
    }
}
