import SwiftUI

// MARK: - #12 周末刷真题 10 秒极速答题卡自动判分 + 错题号直通复盘（100% 端侧离线）

struct QuickAnswerSheetGraderPage: View {
    @State private var subject: String = "数学"
    @State private var questionCount: Int = 12
    @State private var pointsPerQuestion: Int = 5
    @State private var userAnswers: [Int: String] = [:]
    @State private var standardKeyInput: String = ""
    @State private var gradedResult: GradeReport?

    private let subjects = ["数学", "物理", "化学", "英语", "语文", "生物"]
    private let choiceLetters = ["A", "B", "C", "D"]

    struct GradeReport: Equatable {
        let totalCount: Int
        let correctCount: Int
        let score: Int
        let maxScore: Int
        let wrongNumbers: [Int]
        let details: [(no: Int, mine: String, std: String, ok: Bool)]

        static func == (lhs: GradeReport, rhs: GradeReport) -> Bool {
            lhs.totalCount == rhs.totalCount && lhs.correctCount == rhs.correctCount && lhs.wrongNumbers == rhs.wrongNumbers
        }
    }

    var body: some View {
        LSPage(no: "CARD", en: "FAST GRADE", title: "10 秒极速对答案",
               subtitle: "刷完纸质卷子一屏快点涂卡，粘贴标答串 1 秒出分，错题号直接进考后复盘。",
               sideTop: "\(userAnswers.count)/\(questionCount)", sideBottom: subject, back: true) {

            // 1. 科目与题数配置
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(subjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    subject = sub
                                }
                                .font(DS.Typography.caption.weight(subject == sub ? .bold : .medium))
                                .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Spacing.tight)
                                .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }

                    HStack {
                        Stepper("题数：\(questionCount) 题", value: $questionCount, in: 4...40, step: 2)
                            .font(DS.Typography.caption)
                        Stepper("每题：\(pointsPerQuestion) 分", value: $pointsPerQuestion, in: 1...10)
                            .font(DS.Typography.caption)
                    }
                }
            }

            // 2. 一屏极速涂卡区（支持单选与多选点击切换）
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("点选你的答案（多选题可连点多个字母）")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Button("清空重涂") {
                            userAnswers.removeAll()
                            gradedResult = nil
                        }
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    }

                    VStack(spacing: DS.Spacing.tight) {
                        ForEach(1...questionCount, id: \.self) { no in
                            HStack(spacing: DS.Spacing.tight) {
                                Text(String(format: "%02d", no))
                                    .font(DS.Typography.small.monospaced().weight(.bold))
                                    .foregroundStyle(DS.Palette.text3)
                                    .frame(width: 26, alignment: .leading)

                                ForEach(choiceLetters, id: \.self) { letter in
                                    let cur = userAnswers[no] ?? ""
                                    let selected = cur.contains(letter)
                                    Button(letter) {
                                        DSHaptics.tap()
                                        toggleChoice(no: no, letter: letter)
                                    }
                                    .font(DS.Typography.caption.weight(.bold))
                                    .foregroundStyle(selected ? Color.black : DS.Palette.text2)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(selected ? DS.Palette.brass : DS.Palette.canvas)
                                    .overlay(Rectangle().stroke(selected ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                }
                            }
                        }
                    }
                }
            }

            // 3. 标准答案输入（支持 1-5 ACBDA 6-8 BCD 或纯字母串）
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("粘贴标准答案（如：1-5 ACBDA 6-12 BCDACBA）")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            if let first = items.first {
                                standardKeyInput = first
                            }
                        }
                        .labelStyle(.iconOnly)
                        .tint(DS.Palette.brass)
                    }

                    TextField("例如：ACBDA BCDA BCD（多选题用空格隔开）", text: $standardKeyInput)
                        .font(DS.Typography.body)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }

            // 4. 判分结果卡
            if let rep = gradedResult {
                DSHeroCard(accent: rep.wrongNumbers.isEmpty ? DS.Palette.success : DS.Palette.accent) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text("客观题得分：\(rep.score) / \(rep.maxScore)")
                                .font(DS.Typography.heroTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text("对 \(rep.correctCount)/\(rep.totalCount)")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(DS.Palette.success)
                        }

                        if rep.wrongNumbers.isEmpty {
                            Text("客观题全对！太稳了！")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.success)
                        } else {
                            Text("做错题号：第 " + rep.wrongNumbers.map(String.init).joined(separator: "、") + " 题")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.warning)

                            ForEach(rep.details.filter { !$0.ok }, id: \.no) { row in
                                Text("第 \(row.no) 题：你选「\(row.mine.isEmpty ? "空" : row.mine)」 → 标答「\(row.std)」")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text2)
                            }

                            Button {
                                DSHaptics.tap()
                                AppRouter.shared.present(.examReview)
                            } label: {
                                Label("带错题号进入「考后四步复盘」拍题建档", systemImage: "arrow.right.circle.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: "1 秒自动判分",
                primaryIcon: "checkmark.seal.fill",
                primaryDisabled: standardKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                primaryAction: { gradeNow() }
            )
        }
    }

    private func toggleChoice(no: Int, letter: String) {
        var cur = userAnswers[no] ?? ""
        if cur.contains(letter) {
            cur = cur.replacingOccurrences(of: letter, with: "")
        } else {
            cur = String((cur + letter).sorted())
        }
        if cur.isEmpty { userAnswers.removeValue(forKey: no) }
        else { userAnswers[no] = cur }
    }

    private func parseStandardAnswers(_ raw: String) -> [String] {
        // 去掉题号如 "1-5"、"1."、"12、" 等，抽出所有 A-D 字母团或连续单选字母
        let upper = raw.uppercased()
        let cleaned = upper.replacingOccurrences(of: "[0-9]+[-–—~][0-9]+|[0-9]+[\\.、\\)）:：]?", with: " ", options: .regularExpression)
        let tokens = cleaned.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        var out: [String] = []
        for tk in tokens {
            let letters = tk.filter { "ABCD".contains($0) }
            guard !letters.isEmpty else { continue }
            if letters.count >= 5 {
                // 形如 ACBDAB 一整串单选答案自动按字符拆开
                for ch in letters { out.append(String(ch)) }
            } else {
                // 短串视作单题答案（如 A 或 ACD 多选），统一字母排序
                out.append(String(letters.sorted()))
            }
        }
        return out
    }

    private func gradeNow() {
        let stds = parseStandardAnswers(standardKeyInput)
        guard !stds.isEmpty else {
            GlobalToastCenter.shared.show("未识别到 A/B/C/D 标准答案，请检查格式", isError: true)
            return
        }
        let total = min(questionCount, stds.count)
        var correct = 0
        var wrongs: [Int] = []
        var details: [(Int, String, String, Bool)] = []
        for i in 1...total {
            let mine = userAnswers[i] ?? ""
            let std = stds[i - 1]
            let ok = !mine.isEmpty && mine == std
            if ok { correct += 1 } else { wrongs.append(i) }
            details.append((i, mine, std, ok))
        }
        gradedResult = GradeReport(
            totalCount: total,
            correctCount: correct,
            score: correct * pointsPerQuestion,
            maxScore: total * pointsPerQuestion,
            wrongNumbers: wrongs,
            details: details
        )
        DSHaptics.success()
        GlobalToastCenter.shared.show("判分完成：\(correct)/\(total) 题正确（\(correct * pointsPerQuestion) 分）")
    }
}
