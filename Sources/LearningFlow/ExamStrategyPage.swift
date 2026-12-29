import SwiftUI

// MARK: - 5 逐题用时与考试策略诊断
//
// 计时埋点在 ExamPracticeStore：切题结算上一题用时，记录改答案次数、跳过与检查标记；
// 交卷后按题型汇总并从本机存档 `ios.exam.strategy` 读历史。

struct ExamTypeStat: Codable, Identifiable, Hashable {
    var type: String
    var count: Int
    var totalSeconds: Double
    var skipped: Int
    var edits: Int
    var correct: Int
    var graded: Int

    var id: String { type }
    var averageSeconds: Double { count == 0 ? 0 : totalSeconds / Double(count) }
    var accuracy: Double? { graded == 0 ? nil : Double(correct) / Double(graded) }
}

struct ExamStrategyDiagnosis: Codable, Identifiable, Hashable {
    var id: String
    var paperID: String
    var title: String
    var subject: String
    var at: String
    var totalSeconds: Double
    var questionCount: Int
    var answeredCount: Int
    var skippedCount: Int
    var checkedCount: Int
    var editCount: Int
    var stats: [ExamTypeStat]
    var advice: [String]

    var averageSeconds: Double {
        questionCount == 0 ? 0 : totalSeconds / Double(questionCount)
    }

    var slowestType: ExamTypeStat? {
        stats.filter { $0.count > 0 }.max { $0.averageSeconds < $1.averageSeconds }
    }
}

@MainActor
enum ExamStrategyArchive {
    static let key = "ios.exam.strategy"

    static func list(store: LocalStore) -> [ExamStrategyDiagnosis] {
        LFStorage.value([ExamStrategyDiagnosis].self, key: key, store: store) ?? []
    }

    static func save(_ diagnosis: ExamStrategyDiagnosis, store: LocalStore) {
        var rows = list(store: store)
        rows.removeAll { $0.id == diagnosis.id }
        rows.insert(diagnosis, at: 0)
        if rows.count > 30 { rows = Array(rows.prefix(30)) }
        LFStorage.save(rows, key: key, store: store)
    }

    static func clear(store: LocalStore) {
        LFStorage.save([ExamStrategyDiagnosis](), key: key, store: store)
    }
}

struct ExamStrategyPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var diagnoses: [ExamStrategyDiagnosis] = []
    @State private var expanded: Set<String> = []
    @State private var confirmClear = false

    var body: some View {
        LSPage(no: "LF-05", en: "STRATEGY",
               title: "考试策略诊断",
               subtitle: "逐题用时、改答案、跳过与检查标记，交卷后一起算账。",
               sideTop: "\(diagnoses.count) 次",
               sideBottom: "POST EXAM") {

            infoCard

            if diagnoses.isEmpty {
                EmptyStateView(icon: "chart.xyaxis.line",
                               title: "还没有诊断记录",
                               message: "到「练习 → 试卷工坊」做一份卷或开一次模拟考，交卷后会自动生成。")
            } else {
                ForEach(diagnoses) { diagnosis in
                    diagnosisCard(diagnosis)
                }
            }

            if !diagnoses.isEmpty {
                Button {
                    confirmClear = true
                } label: {
                    Text("清空诊断历史")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
        .onAppear {
            diagnoses = ExamStrategyArchive.list(store: store)
            if expanded.isEmpty, let first = diagnoses.first {
                expanded.insert(first.id)
            }
        }
        .confirmationDialog("清空全部诊断记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                ExamStrategyArchive.clear(store: store)
                diagnoses = []
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只删除本机的策略诊断历史，不影响试卷、成绩与错题。")
        }
    }

    private var infoCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                LSCardHeader(kicker: "HOW / 怎么记录")
                Text("作答时自动累计每题用时；改答案、跳过、点检查标记都会单独计数。交卷后按题型算平均耗时与正确率，给出耗时题型和跳题建议。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Text("记录只存在本机，随主存档同步；不改变服务端判分。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func diagnosisCard(_ diagnosis: ExamStrategyDiagnosis) -> some View {
        let open = expanded.contains(diagnosis.id)
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        if open { expanded.remove(diagnosis.id) } else { expanded.insert(diagnosis.id) }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack(spacing: DS.Spacing.tight) {
                            Text(diagnosis.title)
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                            Image(systemName: open ? "chevron.up" : "chevron.down")
                                .font(DS.Typography.micro.weight(.bold))
                                .foregroundStyle(DS.Palette.text4)
                        }
                        HStack(spacing: DS.Spacing.tight) {
                            if !diagnosis.subject.isEmpty { Chip(text: diagnosis.subject) }
                            Chip(text: diagnosis.at)
                            Chip(text: clock(diagnosis.totalSeconds))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                LSStatStrip(items: [
                    .init(value: clock(diagnosis.totalSeconds), label: "总用时", hot: true),
                    .init(value: "\(diagnosis.skippedCount)", label: "跳过"),
                    .init(value: "\(diagnosis.editCount)", label: "改答案")
                ])

                HStack(spacing: DS.Spacing.tight) {
                    Text("平均每题 \(Int(diagnosis.averageSeconds.rounded())) 秒")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    if let slowest = diagnosis.slowestType {
                        Text("最耗时：\(slowest.type) \(Int(slowest.averageSeconds.rounded())) 秒")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }

                if open {
                    Text("建议")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    ForEach(Array(diagnosis.advice.indices), id: \.self) { index in
                        let line = diagnosis.advice[index]
                        HStack(alignment: .top, spacing: DS.Spacing.tight) {
                            Text("\(index + 1)")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 12)
                            Text(line)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !diagnosis.stats.isEmpty {
                        Text("按题型")
                            .font(DS.Typography.label)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.text4)
                            .padding(.top, DS.Spacing.xxs)
                        ForEach(diagnosis.stats) { stat in
                            HStack(spacing: DS.Spacing.sm) {
                                Text(stat.type)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text2)
                                    .frame(width: 52, alignment: .leading)
                                Text("\(stat.count) 题")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                                Text("均 \(Int(stat.averageSeconds.rounded()))s")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text4)
                                Spacer()
                                if let accuracy = stat.accuracy {
                                    Text("正确 \(Int(accuracy * 100))%")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(accuracy >= 0.7 ? DS.Palette.success : DS.Palette.warning)
                                }
                                if stat.skipped > 0 {
                                    Text("跳 \(stat.skipped)")
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(DS.Palette.danger)
                                }
                            }
                            .padding(.vertical, DS.Spacing.xs)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}