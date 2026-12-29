import SwiftUI

/// 题库导入：把粘贴的题目文本解析后写入管理员自己的题库。
/// 接口 /api/admin/exam/import 在服务端校验管理员身份；导入后可在热更新发布里刷新版本。
struct AdminExamView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var state: ExamState?
    @State private var subject = ""
    @State private var stage = "高中"
    @State private var grade = ""
    @State private var text = ""
    @State private var importing = false
    @State private var notice: String?

    var body: some View {
        LSPage(no: "02", en: "BANK", title: "题库导入",
               subtitle: "粘贴题目文本，解析后写入管理员题库。",
               sideTop: "EXAM", sideBottom: state.map { "\($0.bankCount)" } ?? "—") {
            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    if let state {
                        AdminKVRow(label: "题库总量", value: "\(state.bankCount) 题")
                        AdminKVRow(label: "绑定账号", value: state.bindName ?? "—", tint: DS.Palette.text2)
                        AdminKVRow(label: "科目分布",
                                   value: state.subjects.isEmpty
                                    ? "—"
                                    : state.subjects.map { "\($0.name) \($0.count)" }.joined(separator: " · "),
                                   last: true)
                    } else {
                        Text(phase == .loading ? "读取题库状态…" : "题库状态未加载")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .padding(.vertical, DS.Spacing.tight)
                    }
                }
            }

            LSSection(index: "01", title: "导入设置", trailing: "IMPORT")
                .padding(.top, DS.Layout.gutter)

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack(spacing: DS.Spacing.control) {
                        Text("科目")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .frame(width: 42, alignment: .leading)
                        Picker("", selection: $subject) {
                            if subjectOptions.isEmpty {
                                Text("请选择").tag("")
                            }
                            ForEach(subjectOptions, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(DS.Palette.text2)
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: DS.Spacing.control) {
                        Text("学段")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .frame(width: 42, alignment: .leading)
                        Picker("", selection: $stage) {
                            Text("高中").tag("高中")
                            Text("初中").tag("初中")
                        }
                        .pickerStyle(.segmented)
                    }

                    HStack(spacing: DS.Spacing.control) {
                        Text("年级")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .frame(width: 42, alignment: .leading)
                        TextField("可留空，例如 高一", text: $grade)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.card3)
                    }
                }
            }

            LSSection(index: "02", title: "题目文本", trailing: "TEXT")
                .padding(.top, DS.Layout.gutter)

            DSCard {
                TextEditor(text: $text)
                    .font(DS.Typography.small.monospaced())
                    .foregroundStyle(DS.Palette.text2)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 220)
                    .padding(DS.Spacing.tight)
                    .studyPanel(DS.Palette.card3)
            }

            HStack(spacing: DS.Spacing.sm) {
                Text("\(text.count) 字符")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text4)
                Spacer(minLength: 0)
                if importing { ProgressView().controlSize(.mini) }
            }
            .padding(.top, DS.Spacing.sm)

            Button {
                Task { await runImport() }
            } label: {
                Text(importing ? "导入中…" : "解析并导入").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(importing || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || subject.isEmpty)
            .padding(.top, DS.Spacing.control)

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("导入成功") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }
        }
        .task { await load() }
    }

    private var subjectOptions: [String] {
        if let subjects = state?.subjects, !subjects.isEmpty {
            return subjects.map(\.name)
        }
        return ["语文", "数学", "英语", "物理", "化学", "生物", "政治", "历史", "地理"]
    }

    private func load() async {
        phase = .loading
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务。")
            return
        }
        do {
            let s = try await client.examState()
            state = s
            if subject.isEmpty { subject = s.subjects.first?.name ?? "数学" }
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func runImport() async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !subject.isEmpty else { return }
        importing = true
        notice = nil
        defer { importing = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let r = try await client.adminImportQuestions(text: body, subject: subject, stage: stage, grade: grade)
            notice = "导入成功：解析 \(r.parsed ?? 0) 题，新增 \(r.added ?? 0) 题，题库现有 \(r.bankCount ?? 0) 题。"
            text = ""
            await load()
        } catch {
            notice = "导入失败：\(error.localizedDescription)"
        }
    }
}
