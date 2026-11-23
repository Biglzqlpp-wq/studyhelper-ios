import SwiftUI
import UIKit

/// 试卷详情：只读查看 + 导出 PDF。
/// 服务端下发的详情不含答案与解析，这里也只排版题干与选项。
struct ExamPaperSheet: View {
    let paper: ExamPaper

    @State private var exportURL: URL?
    @State private var exportFailed = false

    var body: some View {
        LSPage(no: "EXAM", en: "PAPER", title: paper.title,
               subtitle: metaLine,
               sideTop: "\(paper.questionCount) 题",
               sideBottom: "\(paper.totalScore ?? 0) 分") {

            exportCard

            ForEach(paper.sections) { section in
                DSCard {
                    VStack(alignment: .leading, spacing: 12) {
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
            VStack(alignment: .leading, spacing: 9) {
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
                    HStack(spacing: 9) {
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                Text("\(question.no).")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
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
                HStack(alignment: .top, spacing: 6) {
                    Text(option.k.isEmpty ? "·" : option.k)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DS.Palette.text4)
                        .frame(width: 12, alignment: .leading)
                    Text(option.v)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(2)
                }
                .padding(.leading, 18)
            }
        }
        .padding(.vertical, 6)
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
