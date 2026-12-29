import SwiftUI
import UIKit

/// 试卷详情：只读查看 + 导出 PDF。
/// 服务端下发的详情不含答案与解析，这里也只排版题干与选项。
struct ExamPaperSheet: View {
    let paper: ExamPaper
    var offlineAnswers: [String: OfflineAnswerKey]? = nil

    @EnvironmentObject private var localStore: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @State private var exportURL: URL?
    @State private var exportFailed = false
    @State private var showPractice = false
    @State private var showMock = false
    @State private var mockPaper: ExamPaper?
    @State private var mockResumeID: String?
    @State private var mockStarting = false
    @State private var mockError: String?
    @State private var draft: ExamDraftStore.Draft?
    @State private var submittedScore: Double?

    var body: some View {
        LSPage(no: "EXAM", en: "PAPER", title: paper.title,
               subtitle: metaLine,
               sideTop: "\(paper.questionCount) 题",
               sideBottom: "\(paper.totalScore ?? 0) 分") {

            practiceCard
            mockCard
            exportCard

            ForEach(paper.sections) { section in
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        LSCardHeader(kicker: section.title.uppercased(),
                                     tag: "\(section.questions.count) 题")
                        ForEach(section.questions) { question in
                            questionBlock(question)
                        }
                    }
                }
            }
        }
        .task {
            if exportURL == nil { generatePDF() }
            await loadSubmitted()
        }
        .onAppear {
            refreshDraft()
            refreshMockState()
        }
        .onChange(of: showPractice) { _, showing in
            guard !showing else { return }
            refreshDraft()
            Task { await loadSubmitted() }
        }
        .onChange(of: showMock) { _, showing in
            guard !showing else { return }
            refreshMockState()
        }
        .sheet(isPresented: $showPractice) {
            ExamPracticeSheet(paper: paper, spaceID: localStore.spaceID, offlineAnswers: offlineAnswers)
        }
        .sheet(item: $mockPaper) { attempt in
            ExamPracticeSheet(paper: attempt, spaceID: localStore.spaceID, mode: .mock, offlineAnswers: offlineAnswers)
        }
    }

    private func refreshDraft() {
        draft = ExamDraftStore.read(spaceID: localStore.spaceID, paperID: paper.id, mode: .practice)
    }

    private func loadSubmitted() async {
        guard let client = await sync.activeClient() else { return }
        if let result = try? await client.examResult(paperID: paper.id) {
            submittedScore = result.score
        }
    }

    private var practiceHint: String {
        if let submittedScore {
            let score = submittedScore.rounded() == submittedScore
                ? String(Int(submittedScore))
                : String(format: "%.1f", submittedScore)
            return "这份卷已经交过，客观题得分 \(score) 分；可以查看逐题结果或再做一次。"
        }
        if let draft {
            let answered = draft.answers.values
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .count
            return "上次做到第 \(draft.index + 1) 题，已答 \(answered) 题；进度已保存在本机，可随时续做。"
        }
        return "逐题作答，支持上一题 / 下一题和题号跳转；交卷后客观题立即判分并给出参考答案与解析。"
    }

    private var practiceButtonTitle: String {
        if submittedScore != nil { return "查看逐题结果 / 再做一次" }
        return draft == nil ? "开始做题" : "继续作答"
    }

    /// 试卷页顶部的「开始做题」入口：有草稿就续做，没草稿就从第一题开始。
    private var practiceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "PRACTICE / 作答",
                             tag: submittedScore != nil ? "已交卷" : (draft == nil ? "未开始" : "有草稿"))
                Text(practiceHint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Button {
                    showPractice = true
                } label: {
                    Text(practiceButtonTitle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
        }
    }

    private func refreshMockState() {
        mockResumeID = UserDefaults.standard.string(forKey: mockResumeKey())
    }

    private func mockResumeKey() -> String {
        "fx.exam.mock.\(localStore.spaceID).\(paper.id)"
    }

    private func beginMock() async {
        guard !mockStarting else { return }
        guard let client = await sync.activeClient() else {
            mockError = "尚未连接到服务端，无法创建模拟考。请检查同步设置后重试。"
            return
        }
        mockStarting = true
        mockError = nil
        defer { mockStarting = false }
        do {
            let attempt: ExamPaper
            if let resumeID = mockResumeID {
                attempt = try await client.examPaper(id: resumeID)
            } else {
                attempt = try await client.examMockStart(sourcePaperID: paper.id)
                UserDefaults.standard.set(attempt.id, forKey: mockResumeKey())
                mockResumeID = attempt.id
            }
            mockPaper = attempt
        } catch {
            if mockResumeID != nil {
                UserDefaults.standard.removeObject(forKey: mockResumeKey())
                mockResumeID = nil
            }
            mockError = "模拟考开局失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    private var mockCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "MOCK EXAM / 整卷模拟考",
                             tag: mockResumeID == nil ? "独立试卷" : "可续考")
                Text("复制成独立试卷，不与练习结果互相覆盖。计时、答题卡、标记、暂停与灵动岛倒计时会在考试中启用。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                if let mockError {
                    ErrorBanner(message: mockError, onRetry: { Task { await beginMock() } })
                }
                Button {
                    Task { await beginMock() }
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        if mockStarting { ProgressView().tint(.white) }
                        Text(mockStarting ? "正在准备试卷…" : (mockResumeID == nil ? "开始整卷模拟考" : "继续 / 查看模拟考"))
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(mockStarting)
            }
        }
    }

    private var metaLine: String {
        var parts: [String] = []
        if !paper.subject.isEmpty { parts.append(paper.subject) }
        if let created = paper.created, !created.isEmpty {
            parts.append(created.replacingOccurrences(of: "T", with: " "))
        }
        if let minutes = paper.minutes, minutes > 0 { parts.append("\(minutes) 分钟") }
        parts.append("\(paper.questionCount) 题")
        parts.append("\(paper.totalScore ?? 0) 分")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var exportCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "EXPORT / 导出", tag: "PDF")
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Text("导出 / 分享 PDF")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                } else if exportFailed {
                    ErrorBanner(message: "PDF 生成失败，可以重试一次。", onRetry: generatePDF)
                } else {
                    HStack(spacing: DS.Spacing.sm) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在生成 PDF…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
                if let note = paper.note, !note.isEmpty {
                    Text(note)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private func questionBlock(_ question: ExamPaperQuestion) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(alignment: .top, spacing: DS.Spacing.tight) {
                Text("\(question.no).")
                    .font(DS.Typography.small.monospaced().weight(.semibold))
                    .foregroundStyle(DS.Palette.accent)
                Text(question.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
                Spacer(minLength: 2)
                Text("\(question.score) 分")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
            ForEach(question.options) { option in
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Text(option.k.isEmpty ? "·" : option.k)
                        .font(DS.Typography.micro.monospaced().weight(.semibold))
                        .foregroundStyle(DS.Palette.text4)
                        .frame(width: 12, alignment: .leading)
                    Text(option.v)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(2)
                }
                .padding(.leading, DS.Spacing.lg)
            }
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func generatePDF() {
        exportFailed = false
        if let url = ExamPaperPDF.write(paper) {
            exportURL = url
        } else {
            exportURL = nil
            exportFailed = true
        }
    }
}

/// 把试卷排成 A4 PDF。只依赖 UIKit 文本绘制，无第三方库。
enum ExamPaperPDF {
    static func write(_ paper: ExamPaper) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8) // A4 @72dpi
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Exam-\(paper.id).pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let margin: CGFloat = 40
        let width = pageRect.width - margin * 2
        let bottom: CGFloat = pageRect.height - 46

        do {
            try renderer.writePDF(to: url) { context in
                var y: CGFloat = 46
                context.beginPage()

                func newPage() {
                    context.beginPage()
                    y = 46
                }

                func draw(_ text: String,
                          font: UIFont,
                          color: UIColor = .black,
                          spacingAfter: CGFloat = 4) {
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: color
                    ]
                    let bounding = (text as NSString).boundingRect(
                        with: CGSize(width: width, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: attributes,
                        context: nil)
                    let height = ceil(bounding.height)
                    if y + height + spacingAfter > bottom {
                        newPage()
                    }
                    (text as NSString).draw(
                        with: CGRect(x: margin, y: y, width: width, height: height + 2),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: attributes,
                        context: nil)
                    y += height + spacingAfter
                }

                draw(paper.title, font: .boldSystemFont(ofSize: 18), spacingAfter: 6)

                var meta: [String] = []
                if !paper.subject.isEmpty { meta.append(paper.subject) }
                if let created = paper.created { meta.append(created.replacingOccurrences(of: "T", with: " ")) }
                meta.append("\(paper.questionCount) 题")
                meta.append("\(paper.totalScore ?? 0) 分")
                draw(meta.joined(separator: " · "),
                     font: .systemFont(ofSize: 10), color: .darkGray, spacingAfter: 14)

                for section in paper.sections {
                    draw(section.title, font: .boldSystemFont(ofSize: 13), spacingAfter: 8)
                    for question in section.questions {
                        draw("\(question.no). \(question.stem)（\(question.score) 分）",
                             font: .systemFont(ofSize: 11), spacingAfter: 4)
                        for option in question.options {
                            let prefix = option.k.isEmpty ? "" : "\(option.k). "
                            draw("　　\(prefix)\(option.v)",
                                 font: .systemFont(ofSize: 10.5), spacingAfter: 2)
                        }
                        y += 6
                    }
                }

                // 页脚提示，避免最后一张看起来像被截断。
                if y + 24 > bottom { newPage() }
                draw("—— 学习助手 · 试卷工坊生成 ——",
                     font: .systemFont(ofSize: 9), color: .lightGray, spacingAfter: 0)
            }
            return url
        } catch {
            return nil
        }
    }
}
