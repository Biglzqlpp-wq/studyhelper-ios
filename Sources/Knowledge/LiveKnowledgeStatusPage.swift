import SwiftUI

// MARK: - Today OS 3.0 活体知识四态与 approved 前置诊断页（绝不无证据误染红）

enum LiveKnowledgeState: String, CaseIterable {
    case weakEvidence = "weak"
    case insufficient = "insufficient"
    case stale = "stale"
    case solid = "solid"

    var label: String {
        switch self {
        case .weakEvidence: return "有证据薄弱"
        case .insufficient: return "证据不足"
        case .stale: return "久未练习"
        case .solid: return "独立稳固"
        }
    }

    var tint: Color {
        switch self {
        case .weakEvidence: return DS.Palette.danger
        case .insufficient: return DS.Palette.text3
        case .stale: return DS.Palette.warning
        case .solid: return DS.Palette.success
        }
    }
}

struct LiveKnowledgeNodeItem: Identifiable, Equatable {
    let id: String
    let subject: String
    let name: String
    let state: LiveKnowledgeState
    let independentCount: Int
    let correctRate: Double
    let hint: String
}

struct LiveKnowledgeStatusPage: View {
    @EnvironmentObject private var sync: SyncEngine

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物"]

    @State private var subject: String = "数学"
    @State private var nodes: [LiveKnowledgeNodeItem] = []
    @State private var loading = false
    @State private var filterState: LiveKnowledgeState? = nil

    // 前置诊断弹窗
    @State private var diagNode: LiveKnowledgeNodeItem?
    @State private var diagQuestions: [ExamQuestion] = []
    @State private var diagIndex = 0
    @State private var diagShowAnswer = false

    var body: some View {
        LSPage(no: "LIVE", en: "MINDMAP V3", title: "活体知识四态",
               subtitle: "严格区分「有证据薄弱」与「证据不足」，没做过题绝不误染红；点击可做 2-3 题前置诊断。",
               sideTop: "\(nodes.count) 点", sideBottom: subject, back: true) {

            // 科目切换
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(subjects, id: \.self) { sub in
                        Button(sub) {
                            DSHaptics.tap()
                            subject = sub
                            Task { await loadNodes() }
                        }
                        .font(.system(size: 12.5, weight: subject == sub ? .bold : .medium))
                        .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                        .padding(.horizontal, DS.Spacing.md)
                        .padding(.vertical, DS.Spacing.tight)
                        .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }

            // 四态筛选统计胶囊
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DS.Spacing.sm) {
                ForEach(LiveKnowledgeState.allCases, id: \.self) { st in
                    let count = nodes.filter { $0.state == st }.count
                    let active = filterState == st
                    Button {
                        DSHaptics.tap()
                        filterState = active ? nil : st
                    } label: {
                        HStack {
                            Circle().fill(st.tint).frame(width: 8, height: 8)
                            Text(st.label)
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text("\(count)")
                                .font(DS.Typography.numericSmall)
                                .foregroundStyle(st.tint)
                        }
                        .padding(.horizontal, DS.Spacing.md)
                        .frame(minHeight: 42)
                        .background(active ? st.tint.opacity(0.18) : DS.Palette.card)
                        .overlay(Rectangle().stroke(active ? st.tint : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            if loading {
                ProgressView("正在计算真实证据四态…")
                    .frame(maxWidth: .infinity)
                    .padding(DS.Spacing.airy)
            } else {
                let shown = filterState == nil ? nodes : nodes.filter { $0.state == filterState }
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(shown) { node in
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                HStack {
                                    Text(node.name)
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    Spacer()
                                    Text(node.state.label)
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(node.state == .insufficient ? DS.Palette.text2 : Color.black)
                                        .padding(.horizontal, DS.Spacing.sm)
                                        .padding(.vertical, DS.Spacing.xxs)
                                        .background(node.state == .insufficient ? DS.Palette.card3 : node.state.tint)
                                }

                                Text(node.hint)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)

                                HStack {
                                    Text("独立答题 \(node.independentCount) 次")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text4)
                                    Spacer()
                                    Button {
                                        DSHaptics.tap()
                                        startDiagnostic(for: node)
                                    } label: {
                                        Label("2-3 题前置诊断", systemImage: "stethoscope")
                                            .font(DS.Typography.caption.weight(.semibold))
                                            .foregroundStyle(DS.Palette.brass)
                                            .padding(.horizontal, DS.Spacing.control)
                                            .padding(.vertical, DS.Spacing.tight)
                                            .background(DS.Palette.brass.opacity(0.14))
                                            .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            await loadNodes()
        }
        .sheet(item: $diagNode) { node in
            diagnosticSheet(node: node)
        }
    }

    private func loadNodes() async {
        loading = true
        defer { loading = false }

        // 1. 优先拉取电脑端 Node Core /api/v3/mindmap/nodes
        if let res = await TodayOSCoreMonitor.getJSON(
            path: "api/v3/mindmap/nodes",
            query: [URLQueryItem(name: "subject", value: subject)],
            sync: sync
        ),
           let raw = res["nodes"] as? [[String: Any]], !raw.isEmpty {
            nodes = raw.compactMap { row in
                guard let name = (row["name"] as? String) ?? (row["knowledge"] as? String) else { return nil }
                let stRaw = (row["state"] as? String) ?? "insufficient"
                let st = LiveKnowledgeState(rawValue: stRaw) ?? .insufficient
                let cnt = (row["independentCount"] as? Int) ?? 0
                let rate = (row["correctRate"] as? Double) ?? 0
                let hint = (row["reason"] as? String) ?? (st == .insufficient ? "独立作答样本不足，先做 2-3 道前置诊断再判定。" : "基于真实独立做题证据判定。")
                return LiveKnowledgeNodeItem(
                    id: (row["id"] as? String) ?? name,
                    subject: subject,
                    name: name,
                    state: st,
                    independentCount: cnt,
                    correctRate: rate,
                    hint: hint
                )
            }
            return
        }

        // 2. 电脑离线：用内嵌 LocalExamBank 考点 + 本地真实 LearningEventStore 计算四态（绝不误染红）
        let bank = LocalExamBank.shared
        let qs: [ExamQuestion] = bank.questions(subject: subject)
        var kpNames = Array(Set(qs.flatMap { $0.knowledge })).sorted()
        if kpNames.isEmpty {
            kpNames = ["函数与导数", "圆锥曲线", "数列综合", "概率统计", "立体几何", "三角与向量"]
        }

        let events = LearningEventStore.shared.events
        let iso = ISO8601DateFormatter()
        let now = Date()

        nodes = kpNames.prefix(24).map { kp in
            let indep = events.filter { ev in
                ev.isIndependentAnswerEvidence && ev.knowledgeIds.contains(kp)
            }
            let total = indep.count
            let correct = indep.filter { $0.result == "correct" }.count
            let rate = total > 0 ? Double(correct) / Double(total) : 0
            let lastDate = indep.compactMap { iso.date(from: $0.timestamp) }.max()
            let daysSince = lastDate.map { Calendar.current.dateComponents([.day], from: $0, to: now).day ?? 0 } ?? 999

            let state: LiveKnowledgeState
            let hint: String
            if total == 0 {
                state = .insufficient
                hint = "暂无独立答题证据（不会误染红），点右侧先做 2 题前置诊断。"
            } else if rate < 0.65 {
                state = .weakEvidence
                hint = "独立作答 \(total) 次，正确率 \(Int(rate * 100))%，建议优先安排短卷修复。"
            } else if daysSince > 14 {
                state = .stale
                hint = "已 \(daysSince) 天未独立练习，建议抽 1 题快速防遗忘。"
            } else if total >= 2 {
                state = .solid
                hint = "独立作答 \(total) 次，正确率 \(Int(rate * 100))%，保持节奏即可。"
            } else {
                state = .insufficient
                hint = "仅有 1 次独立记录，再独立验证 1 次即可确认是否稳固。"
            }

            return LiveKnowledgeNodeItem(
                id: "\(subject)-\(kp)",
                subject: subject,
                name: kp,
                state: state,
                independentCount: total,
                correctRate: rate,
                hint: hint
            )
        }
    }

    private func startDiagnostic(for node: LiveKnowledgeNodeItem) {
        let bank = LocalExamBank.shared
        let pool = bank.questions(subject: node.subject)
        let exact = pool.filter { $0.knowledge.contains(node.name) || $0.stem.contains(node.name) }
        let chosen = Array((exact.isEmpty ? pool : exact).prefix(3))
        guard !chosen.isEmpty else {
            GlobalToastCenter.shared.show("本机题库暂无该考点已审题，连回电脑 Node 核心可拉取更多")
            return
        }
        diagQuestions = chosen
        diagIndex = 0
        diagShowAnswer = false
        diagNode = node
    }

    @ViewBuilder
    private func diagnosticSheet(node: LiveKnowledgeNodeItem) -> some View {
        NavigationStack {
            let q = diagQuestions.indices.contains(diagIndex) ? diagQuestions[diagIndex] : nil
            LSPage(no: "DIAG", en: "APPROVED", title: "前置诊断 · \(node.name)",
                   subtitle: "只用已审（approved）题，独立完成再核对，直接刷新四态证据。",
                   sideTop: "\(min(diagIndex + 1, diagQuestions.count))/\(diagQuestions.count)", sideBottom: "REAL", back: false) {
                if let q {
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.control) {
                            Text("[\(q.typeLabel)] 第 \(diagIndex + 1) 题")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.brass)
                            Text(q.stem)
                                .font(DS.Typography.reading)
                                .foregroundStyle(DS.Palette.text1)
                            ForEach(q.options) { opt in
                                Text(opt.k.isEmpty ? opt.v : "\(opt.k). \(opt.v)")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text2)
                            }
                        }
                    }

                    if diagShowAnswer {
                        DSCard(padding: DS.Layout.gutter) {
                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                Text("参考答案：\(q.answer ?? "略")")
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.success)
                                if let ana = q.analysis, !ana.isEmpty {
                                    Text(ana)
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text2)
                                }
                            }
                        }
                        HStack(spacing: DS.Spacing.sm) {
                            Button("独立做错了") {
                                recordDiagnosticAnswer(q: q, node: node, correct: false)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button("独立做对了") {
                                recordDiagnosticAnswer(q: q, node: node, correct: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    } else {
                        Button("我已独立想完 / 写完，核对答案") {
                            DSHaptics.tap()
                            diagShowAnswer = true
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("退出") { diagNode = nil }
                }
            }
        }
        .studyToneColorScheme()
    }

    private func recordDiagnosticAnswer(q: ExamQuestion, node: LiveKnowledgeNodeItem, correct: Bool) {
        if let ev = LearningEventV1.answer(
            questionId: q.id,
            subject: node.subject,
            knowledgeIds: [node.name],
            evidence: correct ? .independentCorrect : .independentIncorrect,
            result: correct ? "correct" : "incorrect"
        ) {
            LearningEventStore.shared.record(ev)
        }
        if diagIndex + 1 < diagQuestions.count {
            diagIndex += 1
            diagShowAnswer = false
        } else {
            diagNode = nil
            GeminiPetStore.shared.notifyLearningEvent(kind: "diag_done", detail: "完成 \(node.name) 前置诊断")
            GlobalToastCenter.shared.show("前置诊断完成，已按真实证据更新考点四态")
            Task { await loadNodes() }
        }
    }
}
