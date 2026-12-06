import SwiftUI

struct MultiScoreSubjectItem: Codable, Equatable, Identifiable {
    var id: String { subject }
    let subject: String
    let score: Double
    let full: Double
}

struct MultiScoreBatch: E2EESyncable, Equatable {
    let id: String
    let examName: String
    let date: String
    let subjects: [MultiScoreSubjectItem]
    let total: Double
    let fullTotal: Double
    let createdAt: String
    let updatedAt: String
}

/// 一次录入整次考试的多科成绩（自动汇总总分并同步云端 + E2EE）
struct MultiSubjectExamSheet: View {
    var onSave: (String, String, [MultiScoreSubjectItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var examName = ""
    @State private var examDate = Date()
    @State private var inputs: [String: String] = [:]

    private let subjectDefs: [(name: String, full: Double)] = [
        ("语文", 150), ("数学", 150), ("英语", 150),
        ("物理", 100), ("化学", 100), ("地理", 100), ("生物", 100)
    ]

    private var parsedItems: [MultiScoreSubjectItem] {
        subjectDefs.compactMap { def in
            guard let raw = inputs[def.name]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let val = Double(raw),
                  val >= 0, val <= def.full else { return nil }
            return MultiScoreSubjectItem(subject: def.name, score: val, full: def.full)
        }
    }

    private var totalScore: Double { parsedItems.reduce(0) { $0 + $1.score } }
    private var totalFull: Double { parsedItems.reduce(0) { $0 + $1.full } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DSCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            LSCardHeader(kicker: "EXAM · 考试信息", tag: "\(parsedItems.count) 科已填")
                            TextField("考试名称（如 高二第二次月考）", text: $examName)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text1)
                                .padding(10)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            DatePicker("考试日期", selection: $examDate, displayedComponents: .date)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                        }
                    }

                    DSCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            LSCardHeader(kicker: "SUBJECTS · 多科一次录入",
                                         tag: totalFull > 0 ? String(format: "%.1f / %.0f", totalScore, totalFull) : "待填")
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                ForEach(subjectDefs, id: \.name) { def in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(def.name) / \(Int(def.full))")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text3)
                                        TextField("选填", text: Binding(
                                            get: { inputs[def.name] ?? "" },
                                            set: { inputs[def.name] = $0 }
                                        ))
                                        .keyboardType(.decimalPad)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.text1)
                                        .padding(8)
                                        .background(DS.Palette.card3)
                                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                    }
                                }
                            }
                            Text("保存后将自动写入本地成绩档案并同步至云端；已配同步密钥时同步加密推送到 Windows 端。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
                .padding(16)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("录入整次考试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并同步") {
                        let df = DateFormatter()
                        df.dateFormat = "yyyy-MM-dd"
                        let finalName = examName.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(finalName.isEmpty ? "阶段考试" : finalName, df.string(from: examDate), parsedItems)
                    }
                    .disabled(parsedItems.isEmpty)
                }
            }
        }
    }
}
