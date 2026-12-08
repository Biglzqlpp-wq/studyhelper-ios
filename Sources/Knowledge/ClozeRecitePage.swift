import PhotosUI
import SwiftUI
import UIKit
import Vision

// MARK: - #3 拍课本/提纲 1 秒变自动挖空背诵卡 & A4 默写纸（100% 端侧离线）

struct ClozeToken: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var isBlank: Bool
    var revealed: Bool = false
}

struct ClozeRecitePage: View {
    @State private var rawText: String = ""
    @State private var tokens: [ClozeToken] = []
    @State private var editingBlanks: Bool = false
    @State private var showScanner = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var scanning = false
    @State private var exportedPDFURL: URL?

    private var blankCount: Int { tokens.filter(\.isBlank).count }
    private var revealedCount: Int { tokens.filter { $0.isBlank && $0.revealed }.count }

    var body: some View {
        LSPage(no: "CLOZE", en: "RECITE PAPER", title: "拍书挖空背诵",
               subtitle: "拍一页政治/历史/生物/化学提纲或笔记，1 秒自动挖空背诵，并能直接打印 A4 默写纸。",
               sideTop: blankCount > 0 ? "\(revealedCount)/\(blankCount)" : "READY", sideBottom: "OFFLINE", back: true) {

            // 1. 拍页或粘贴原料
            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            DSHaptics.tap()
                            showScanner = true
                        } label: {
                            Label("拍课本/提纲", systemImage: "camera.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(!DocumentScanner.isAvailable)

                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("相册选页", systemImage: "photo")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                        }

                        PasteButton(payloadType: String.self) { items in
                            if let first = items.first?.trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty {
                                rawText = first
                                buildAutoCloze(from: first)
                            }
                        }
                        .labelStyle(.iconOnly)
                        .tint(DS.Palette.brass)
                    }

                    if scanning {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("端侧识别文字并智能挑关键词挖空中…")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }

                    if tokens.isEmpty {
                        TextEditor(text: $rawText)
                            .font(DS.Typography.body)
                            .frame(height: 110)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        Button("一键自动挖空这段内容") {
                            DSHaptics.tap()
                            buildAutoCloze(from: rawText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }

            // 2. 屏幕遮罩背诵区
            if !tokens.isEmpty {
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(editingBlanks ? "调整空位：点击任意词设为/取消挖空" : "点深色遮罩块掀开核对（已揭 \(revealedCount)/\(blankCount)）")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(editingBlanks ? DS.Palette.warning : DS.Palette.brass)
                            Spacer()
                            Button(editingBlanks ? "开始背诵" : "手动调空") {
                                DSHaptics.tap()
                                editingBlanks.toggle()
                            }
                            .font(DS.Typography.small.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                        }

                        ClozeFlowLayout(spacing: 6) {
                            ForEach(tokens.indices, id: \.self) { idx in
                                let tk = tokens[idx]
                                Button {
                                    DSHaptics.tap()
                                    if editingBlanks {
                                        tokens[idx].isBlank.toggle()
                                        tokens[idx].revealed = false
                                    } else if tk.isBlank {
                                        tokens[idx].revealed.toggle()
                                    }
                                } label: {
                                    if tk.isBlank && !tk.revealed && !editingBlanks {
                                        Text(String(repeating: "＿", count: max(2, min(8, tk.text.count))))
                                            .font(DS.Typography.reading.weight(.semibold))
                                            .foregroundStyle(DS.Palette.brass)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(DS.Palette.accentSoft)
                                            .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.6), lineWidth: 1))
                                    } else {
                                        Text(tk.text)
                                            .font(DS.Typography.reading.weight(tk.isBlank ? .semibold : .regular))
                                            .foregroundStyle(tk.isBlank ? DS.Palette.success : DS.Palette.text1)
                                            .padding(.horizontal, tk.isBlank || editingBlanks ? 6 : 1)
                                            .padding(.vertical, 4)
                                            .background(tk.isBlank ? DS.Palette.success.opacity(0.14) : Color.clear)
                                            .overlay(
                                                Rectangle().stroke(
                                                    tk.isBlank ? DS.Palette.success.opacity(0.5) : (editingBlanks ? DS.Palette.separator : Color.clear),
                                                    lineWidth: 1
                                                )
                                            )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 8) {
                            Button("全部重新盖住") {
                                DSHaptics.tap()
                                for i in tokens.indices { tokens[i].revealed = false }
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button("全部掀开核对") {
                                DSHaptics.tap()
                                for i in tokens.indices { tokens[i].revealed = true }
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }

                if let exportedPDFURL {
                    ShareLink(item: exportedPDFURL) {
                        Label("分享 / 打印 A4 挖空默写纸 PDF", systemImage: "paperplane.circle.fill")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.success)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DS.Palette.success.opacity(0.14))
                            .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !tokens.isEmpty {
                StickyBottomActionBar(
                    primaryTitle: "生成 A4 挖空默写纸（可打印）",
                    primaryIcon: "doc.text.fill",
                    primaryAction: { exportClozeWorksheet(directPrint: false) },
                    secondaryTitle: "重拍新页",
                    secondaryAction: {
                        tokens = []
                        exportedPDFURL = nil
                    }
                )
            }
        }
        .sheet(isPresented: $showScanner) {
            DocumentScanner { imgs in
                if let first = imgs.first { runOCRAndCloze(image: first) }
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard let first = items.first else { return }
            Task {
                if let data = try? await first.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    runOCRAndCloze(image: img)
                }
                pickerItems = []
            }
        }
    }

    private func runOCRAndCloze(image: UIImage) {
        guard let cg = image.cgImage else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([req])
            let lines = (req.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string }
            let full = lines.joined(separator: "\n")
            await MainActor.run {
                rawText = full
                buildAutoCloze(from: full)
                scanning = false
            }
        }
    }

    private func buildAutoCloze(from text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        // 按标点与短语切块，自动挖空年份数字、引号专有名词、以及每句核心关键片段
        let separators = CharacterSet(charactersIn: "，。；：！？、（）()“”\"\"《》\n ")
        var result: [ClozeToken] = []
        var buf = ""
        var inQuote = false
        var chunkIndex = 0

        func flush() {
            let s = buf.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { buf = ""; return }
            let hasDigits = s.rangeOfCharacter(from: .decimalDigits) != nil
            let isKeyTerm = inQuote || hasDigits || (s.count >= 2 && s.count <= 6 && chunkIndex % 3 == 1)
            result.append(ClozeToken(text: s, isBlank: isKeyTerm))
            chunkIndex += 1
            buf = ""
        }

        for ch in clean {
            if ch == "“" || ch == "《" {
                flush()
                result.append(ClozeToken(text: String(ch), isBlank: false))
                inQuote = true
                continue
            }
            if ch == "”" || ch == "》" {
                flush()
                inQuote = false
                result.append(ClozeToken(text: String(ch), isBlank: false))
                continue
            }
            if let scalar = ch.unicodeScalars.first, separators.contains(scalar) {
                flush()
                if ch != " " {
                    result.append(ClozeToken(text: String(ch), isBlank: false))
                }
            } else {
                buf.append(ch)
                if buf.count >= 6 { flush() }
            }
        }
        flush()
        tokens = result
        if tokens.filter(\.isBlank).isEmpty && tokens.count > 2 {
            for i in stride(from: 1, to: tokens.count, by: 3) {
                tokens[i].isBlank = true
            }
        }
        GlobalToastCenter.shared.show("已自动挖出 \(tokens.filter(\.isBlank).count) 个记忆空位，点色块即可背诵")
    }

    private func exportClozeWorksheet(directPrint: Bool) {
        var blankNum = 0
        var ansList: [String] = []
        var body = ""
        for tk in tokens {
            if tk.text == "\n" {
                body += "<br/>"
            } else if tk.isBlank {
                blankNum += 1
                ansList.append("(\(blankNum)) \(tk.text)")
                let underline = String(repeating: "&nbsp;", count: max(6, tk.text.count * 3))
                body += "<span style='border-bottom:1.5px solid #111;padding:0 4px;margin:0 2px;font-size:11px;color:#666;'>(\(blankNum))\(underline)</span>"
            } else {
                body += tk.text
                    .replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
            }
        }
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, "PingFang SC", sans-serif; color: #111; padding: 14px; line-height: 2.1; font-size: 14.5px; }
        h1 { font-size: 18px; margin: 0 0 6px; border-bottom: 2px solid #111; padding-bottom: 6px; }
        .ans { margin-top: 28px; padding-top: 12px; border-top: 1.5px dashed #666; font-size: 12px; color: #333; line-height: 1.8; }
        </style></head><body>
        <h1>挖空专项默写纸（共 \(blankNum) 空）</h1>
        <div>\(body)</div>
        <div class="ans"><b>核对原词（折叠后独立默写）：</b><br/>\(ansList.joined(separator: " ｜ "))</div>
        </body></html>
        """
        let doc = StudyPrintDocument(
            kind: .recitation,
            title: "挖空专项默写纸",
            subtitle: "共 \(blankNum) 空",
            html: html,
            itemCount: blankNum,
            estimatedPages: 1
        )
        if directPrint {
            StudyPrintService.print(document: doc)
        } else if let data = StudyPrintService.pdfData(from: doc),
                  let url = StudyPrintService.writeTemporary(data, title: "挖空专项默写纸") {
            exportedPDFURL = url
            GlobalToastCenter.shared.show("A4 挖空默写纸已生成，可直接打印或分享")
        }
    }
}

/// 自动换行流式布局，让挖空文本像正常段落一样自然排版。
private struct ClozeFlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x + s.width > maxW && x > 0 {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
