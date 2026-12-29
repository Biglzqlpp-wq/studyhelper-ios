import PhotosUI
import SwiftUI
import UIKit

/// Today OS 3.0 考后四步复盘主工作台：
/// Step 1 拍卷三留档（原图/OCR/人工修订 + 指尖涂鸦 + Live Text 划词 + 无线传电脑）
/// Step 2 标错题/蒙对/过程错与多维失因（同卷幂等保存 + 滑动对比镜 + 红膜抽背）
/// Step 3 一键生成 同科复练短卷 & A4 错题小册子（支持脱敏开关 + AirPrint/分享）
/// Step 4 四阶掌握证据链回填（绝不靠看解析虚标掌握）
struct ExamReviewV3Page: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var reviewStore = ExamReviewV3Store.shared

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物", "地理"]

    @State private var stepIndex: Int = 0
    @State private var subject: String = "数学"
    @State private var examTitle: String = "数学考后复盘"
    @State private var examDate: String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }()
    @State private var scoreText: String = ""

    // 当前正在编辑的错题条目
    @State private var entries: [ReviewQuestionEntry] = []
    @State private var draftQuestionNo: String = "第 1 题"
    @State private var draftKnowledge: String = ""
    @State private var draftOutcome: ReviewOutcomeKind = .wrong
    @State private var draftReasons: Set<ReviewReasonTag> = []
    @State private var draftOcrRaw: String = ""
    @State private var draftEdited: String = ""
    @State private var draftSolution: String = ""
    @State private var draftOriginalImage: UIImage?
    @State private var draftSketchOverlay: UIImage?
    @State private var draftAttemptImage: UIImage?

    // 媒体与工具弹窗
    @State private var showDocScanner = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var attemptPickerItems: [PhotosPickerItem] = []
    @State private var showSketchSheet = false
    @State private var showLiveTextSheet = false

    // Step 3 & 4 短卷与导出状态
    @State private var currentSession: ExamReviewSessionV3?
    @State private var currentPack: TargetShortPackV3?
    @State private var desensitizedPrint = true
    @State private var useComputer = false
    @State private var exportedPDFURL: URL?
    @State private var busy = false
    @State private var variantQuestions: [ExamQuestion] = []

    var body: some View {
        LSPage(no: "REV", en: "EXAM V3", title: "考后四步复盘",
               subtitle: "拍卷留档 → 标失因 → 出 18 分钟 A4 短卷 → 回填四阶掌握证据。",
               sideTop: "STEP \(stepIndex + 1)/4", sideBottom: subject, back: true) {

            FlowStepHeader(
                steps: ["拍卷留档", "标多维失因", "出18分短卷", "回填掌握"],
                currentIndex: stepIndex,
                accent: DS.Palette.accent
            ) { idx in
                guard !busy else { return }
                if idx >= 2 && stepIndex <= 1 { saveSessionAndMoveToStep3() }
                else { stepIndex = idx }
            }

            if stepIndex == 0 {
                step1CaptureView
            } else if stepIndex == 1 {
                step2TagAndCompareView
            } else if stepIndex == 2 {
                step3PackAndPrintView
            } else {
                step4MasteryEvidenceView
            }
        }
        .disabled(busy)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar.disabled(busy)
        }
        .sheet(isPresented: $showDocScanner) {
            DocumentScanner { imgs in
                if let first = imgs.first {
                    draftOriginalImage = first
                    GlobalToastCenter.shared.show("已保存高清原图，可用 Live Text 划题或指尖画辅助线")
                }
            }
        }
        .sheet(isPresented: $showSketchSheet) {
            if let img = draftOriginalImage {
                SketchAnnotationSheet(baseImage: img, initialOverlay: draftSketchOverlay) { overlay in
                    draftSketchOverlay = overlay
                    GlobalToastCenter.shared.show("已保存独立涂鸦批注层（原图未修改）")
                }
            }
        }
        .sheet(isPresented: $showLiveTextSheet) {
            if let img = draftOriginalImage {
                LiveTextCaptureSheet(image: img) { snippet in
                    if draftOcrRaw.isEmpty { draftOcrRaw = snippet }
                    draftEdited = snippet
                    GlobalToastCenter.shared.show("已填入修订题干（保留原始 OCR 留档）")
                }
                .environmentObject(store)
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard let first = items.first else { return }
            Task {
                if let data = try? await first.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    draftOriginalImage = img
                }
                pickerItems = []
            }
        }
        .onChange(of: attemptPickerItems) { _, items in
            guard let first = items.first else { return }
            Task {
                if let data = try? await first.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    draftAttemptImage = img
                }
                attemptPickerItems = []
            }
        }
    }

    // MARK: - Step 1: 拍卷三留档 + 涂鸦 + Live Text

    private var step1CaptureView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "SESSION · 考试记录", tag: subject)
                    if entries.isEmpty, !hasDraft,
                       let last = reviewStore.generatedPacks.first(where: { $0.ownerSpace == store.spaceID && $0.subject == subject }),
                       let session = reviewStore.sessions.first(where: { $0.id == last.reviewSessionID && $0.ownerSpace == store.spaceID }) {
                        Button("继续复练 · \(last.title)") {
                            currentSession = session
                            currentPack = last
                            entries = session.entries
                            examDate = session.examDate
                            examTitle = session.title
                            scoreText = session.scoreText
                            draftQuestionNo = "第 \(entries.count + 1) 题"
                            stepIndex = 3
                        }
                        .foregroundStyle(DS.Palette.brass)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(subjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    guard subject != sub else { return }
                                    if !entries.isEmpty || hasDraft {
                                        GlobalToastCenter.shared.show("当前卷有题目，先保存本卷再切换学科")
                                        return
                                    }
                                    currentSession = nil
                                    currentPack = nil
                                    subject = sub
                                    if examTitle.hasSuffix("考后复盘") {
                                        examTitle = "\(sub)考后复盘"
                                    }
                                }
                                .font(.system(size: 12, weight: subject == sub ? .bold : .medium))
                                .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Spacing.tight)
                                .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }

                    TextField("考试名称（如：12月数学月考）", text: $examTitle)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("日期 YYYY-MM-DD", text: $examDate)
                            .font(DS.Typography.caption)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("考分（可选，脱敏打印会隐藏）", text: $scoreText)
                            .font(DS.Typography.caption)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "THREE ARCHIVES · 原图 + OCR + 人工修订", tag: draftOriginalImage != nil ? "已留原图" : "待拍")

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            DSHaptics.tap()
                            showDocScanner = true
                        } label: {
                            Label("扫描拍卷", systemImage: "doc.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(!DocumentScanner.isAvailable)

                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("相册选卷", systemImage: "photo")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .studyPanel(DS.Palette.card3)
                        }

                        Button {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .wirelessScanner
                        } label: {
                            Image(systemName: "desktopcomputer.and.arrow.down")
                                .font(DS.Typography.body.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                                .frame(width: 44, height: 44)
                                .studyPanel(DS.Palette.card3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("无线高拍传电脑")
                    }

                    if let img = draftOriginalImage {
                        ZStack {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 200)
                            if let sketch = draftSketchOverlay {
                                Image(uiImage: sketch)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 200)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .background(Color.black)

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                DSHaptics.tap()
                                showLiveTextSheet = true
                            } label: {
                                Label("Live Text 划题/划词", systemImage: "text.viewfinder")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button {
                                DSHaptics.tap()
                                showSketchSheet = true
                            } label: {
                                Label("指尖画辅助线", systemImage: "pencil.tip.crop.circle")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }

                    Text("人工修订题干（与原始 OCR 分开保存）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    TextEditor(text: $draftEdited)
                        .font(DS.Typography.body)
                        .frame(height: 82)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Step 2: 标错题/蒙对/过程错 + 多维失因 + 滑动对比镜 + 红膜抽背

    private var step2TagAndCompareView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    connectionToggle
                    LSCardHeader(kicker: "DIAGNOSIS · 失因标注", tag: "已录 \(entries.count) 题")

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("题号（如 第12题）", text: $draftQuestionNo)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("薄弱考点（如 导数极值）", text: $draftKnowledge)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    // 错题 / 蒙对 / 过程错
                    HStack(spacing: DS.Spacing.sm) {
                        ForEach(ReviewOutcomeKind.allCases) { kind in
                            let on = draftOutcome == kind
                            Button(kind.label) {
                                DSHaptics.tap()
                                draftOutcome = kind
                            }
                            .font(.system(size: 12.5, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Color.white : DS.Palette.text2)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(on ? DS.Palette.accent : DS.Palette.card3)
                            .overlay(Rectangle().stroke(on ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                        }
                    }

                    // 多维失因标签
                    Text("多选失因（真实归因，不强行单选）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DS.Spacing.tight) {
                        ForEach(ReviewReasonTag.allCases) { tag in
                            let selected = draftReasons.contains(tag)
                            Button {
                                DSHaptics.tap()
                                if selected { draftReasons.remove(tag) } else { draftReasons.insert(tag) }
                            } label: {
                                HStack(spacing: DS.Spacing.xs) {
                                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                                        .font(DS.Typography.small)
                                    Text(tag.rawValue)
                                        .font(DS.Typography.caption)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(selected ? DS.Palette.brass : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.control)
                                .frame(minHeight: 38)
                                .background(selected ? DS.Palette.brass.opacity(0.14) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(selected ? DS.Palette.brass.opacity(0.6) : DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    TextField("标准解答关键步骤（供对比镜与红膜抽背）", text: $draftSolution)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    HStack(spacing: DS.Spacing.sm) {
                        PhotosPicker(selection: $attemptPickerItems, maxSelectionCount: 1, matching: .images) {
                            Label(draftAttemptImage == nil ? "拍我的手写过程(对比镜)" : "已传手写过程", systemImage: "rectangle.split.2x1")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .studyPanel(DS.Palette.card3)
                        }

                        Button {
                            appendDraftEntry()
                        } label: {
                            Label("加入本卷清单", systemImage: "plus.circle.fill")
                                .font(DS.Typography.caption.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                }
            }

            // #21 滑动对比镜
            if let attemptImg = draftAttemptImage {
                SolutionCompareSliderView(myAttemptImage: attemptImg, standardText: draftSolution)
            }

            // #10 红膜遮盖独立回忆
            if draftOriginalImage != nil || !draftEdited.isEmpty {
                RedFilmRecallView(image: draftOriginalImage, stemText: draftEdited, answerText: draftSolution)
            }

            if !entries.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSCardHeader(kicker: "LIST · 本场待复盘清单", tag: "\(entries.count) 题")
                        ForEach(entries) { e in
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text("\(e.questionNo) · \(e.knowledgeTag)［\(e.outcome.label)］")
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    Text(e.reasons.map(\.rawValue).joined(separator: " / "))
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.brass)
                                }
                                Spacer()
                                Button {
                                    entries.removeAll { $0.id == e.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text4)
                                        .padding(DS.Spacing.tight)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, DS.Spacing.xs)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Step 3: 生成 同科复练短卷 + A4 错题册 + 脱敏打印

    private var step3PackAndPrintView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "PRACTICE · 同科短卷", tag: subject)
                    Text("优先选择相关考点，同科题补足时长。电脑未连接时使用本机题库。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    Toggle(isOn: $desensitizedPrint) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("脱敏打印 / 分享模式")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Text("隐藏卷名、考分和失因。分享前请检查题干中的个人信息。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    }
                    .tint(DS.Palette.brass)

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            generatePackNow()
                        } label: {
                            Label(busy ? "组卷中…" : "生成 18 分钟短卷", systemImage: "sparkles.rectangle.stack")
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(busy)

                        Button {
                            exportMistakeBooklet()
                        } label: {
                            Label("拼 A4 错题册", systemImage: "doc.richtext")
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(currentSession == nil && entries.isEmpty)
                    }

                    Button {
                        findRelatedQuestions()
                    } label: {
                        Label("找两道同考点练习题", systemImage: "arrow.triangle.2.circlepath")
                            .font(DS.Typography.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(entries.isEmpty)
                }
            }

            if !variantQuestions.isEmpty {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSCardHeader(kicker: "RETRY · 同考点练习", tag: "本机题库")
                        ForEach(variantQuestions) { q in
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                Text(q.knowledge.joined(separator: " · "))
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.brass)
                                Text(q.stem)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                ForEach(Array(q.options.enumerated()), id: \.offset) { _, option in
                                    Text(option.k.isEmpty ? option.v : "\(option.k). \(option.v)")
                                        .font(DS.Typography.caption)
                                }
                                DisclosureGroup("核对答案") {
                                    Text([q.answer, q.analysis].compactMap { $0 }.joined(separator: "\n"))
                                        .font(DS.Typography.caption)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .tint(DS.Palette.brass)
                            }
                            .padding(DS.Spacing.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.warning.opacity(0.4), lineWidth: 1))
                        }
                    }
                }
            }

            if let pack = currentPack {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: pack.source == "node-core-approved" ? "电脑 · 已审核" : "本机 · 同科题库",
                                     tag: "约 \(pack.totalMinutes) 分钟")
                        Text(pack.title)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)

                        ForEach(Array(pack.items.enumerated()), id: \.element.id) { idx, q in
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("第 \(idx + 1) 题 · \(q.typeLabel) · \(q.knowledge)（\(q.estimatedMinutes)m）")
                                    .font(DS.Typography.small.weight(.semibold))
                                    .foregroundStyle(DS.Palette.brass)
                                Text(q.stem)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(3)
                            }
                            .padding(DS.Spacing.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                let doc = reviewStore.buildShortPackPrintDocument(
                                    pack: pack,
                                    session: currentSession,
                                    desensitized: desensitizedPrint
                                )
                                StudyPrintService.print(document: doc)
                            } label: {
                                Label("AirPrint 打印", systemImage: "printer.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button {
                                let doc = reviewStore.buildShortPackPrintDocument(
                                    pack: pack,
                                    session: currentSession,
                                    desensitized: desensitizedPrint
                                )
                                if let data = StudyPrintService.pdfData(from: doc),
                                   let url = StudyPrintService.writeTemporary(data, title: doc.title) {
                                    exportedPDFURL = url
                                    GlobalToastCenter.shared.show("A4 PDF 已生成，可直接 AirDrop 或发打印店")
                                }
                            } label: {
                                Label("导 PDF 分享", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }

                        if let exportedPDFURL {
                            ShareLink(item: exportedPDFURL) {
                                Label("点击发送 / AirDrop PDF 文件", systemImage: "paperplane.circle.fill")
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.success)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(DS.Palette.success.opacity(0.14))
                                    .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Step 4: 四阶掌握证据链回填

    private var step4MasteryEvidenceView: some View {
        VStack(spacing: DS.Spacing.md) {
            let activePack = currentPack
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "REVIEW · 我的作答", tag: subject)
                    Text("看过提示后做对选「已订正」。首次独立做对后，隔天再来验证。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                }
            }

            if let pack = activePack {
                if pack.source == "node-core-approved" {
                    if pack.sentToComputer == true {
                        Text("电脑已收首次作答，后续复做留在本机。").font(DS.Typography.caption)
                    } else {
                        Button("提交全卷作答到我的电脑") {
                            busy = true
                            Task {
                                let status = await reviewStore.submitPack(pack, space: store.spaceID, sync: sync)
                                currentPack = reviewStore.generatedPacks.first { $0.id == pack.id && $0.ownerSpace == store.spaceID }
                                busy = false
                                GlobalToastCenter.shared.show(status)
                            }
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
                ForEach(pack.items) { item in
                    DSCard(padding: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text("\(item.knowledge) · \(item.typeLabel)")
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Spacer()
                                Text(item.mastery.shortBadge)
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(item.mastery == .spacedMastered || item.mastery == .independentOnce ? DS.Palette.success : DS.Palette.brass)
                            }
                            Text(item.stem)
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)

                            HStack(spacing: DS.Spacing.tight) {
                                ForEach(MasteryEvidenceStage.allCases) { st in
                                    let on = item.mastery == st
                                    Button(st.shortBadge) {
                                        DSHaptics.tap()
                                        let message = reviewStore.recordMasteryEvidence(
                                            packID: pack.id, itemID: item.id, stage: st, space: store.spaceID)
                                        currentPack = reviewStore.generatedPacks.first { $0.id == pack.id && $0.ownerSpace == store.spaceID }
                                        GlobalToastCenter.shared.show(message)
                                    }
                                    .font(.system(size: 10.5, weight: on ? .bold : .medium))
                                    .foregroundStyle(on ? Color.black : DS.Palette.text2)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(on ? DS.Palette.success : DS.Palette.card3)
                                    .overlay(Rectangle().stroke(on ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
                                }
                            }
                        }
                    }
                }
            } else {
                DSCard(padding: DS.Layout.gutter) {
                    Text("请先在 Step 3 生成一份 18 分钟靶向短卷，做完后回到这里勾选四阶掌握证据。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
    }

    // MARK: - 底部单手拇指步骤推进栏

    private var bottomBar: some View {
        let primaryTitle: String = {
            switch stepIndex {
            case 0: return "下一步：标多维失因"
            case 1: return useComputer ? "保存并提交到我的电脑" : "保存到本机，下一步组卷"
            case 2: return currentPack == nil ? "生成同科短卷" : "回填作答"
            default: return "完成本次考后复盘"
            }
        }()
        return StickyBottomActionBar(
            primaryTitle: primaryTitle,
            primaryIcon: stepIndex == 3 ? "checkmark.seal.fill" : "arrow.right",
            primaryBusy: busy,
            primaryAction: {
                switch stepIndex {
                case 0:
                    stepIndex = 1
                case 1:
                    saveSessionAndMoveToStep3()
                case 2:
                    if currentPack == nil { generatePackNow() } else { stepIndex = 3 }
                default:
                    guard let pack = currentPack else { stepIndex = 2; return }
                    if pack.items.contains(where: { $0.mastery == .unverified }) {
                        GlobalToastCenter.shared.show("进度已保存，可从本学科继续复练")
                    } else {
                        GeminiPetStore.shared.notifyLearningEvent(kind: "review_done", detail: "\(subject)考后复盘完成")
                        GlobalToastCenter.shared.show("本次复练已保存在本机")
                    }
                    currentPack = nil
                    currentSession = nil
                    entries = []
                    useComputer = false
                    scoreText = ""
                    draftQuestionNo = "第 1 题"
                    variantQuestions = []
                    stepIndex = 0
                }
            },
            secondaryTitle: stepIndex > 0 ? "上一步" : nil,
            secondaryAction: stepIndex > 0 ? { stepIndex -= 1 } : nil
        )
    }

    // MARK: - 逻辑动作

    @ViewBuilder
    private var connectionToggle: some View {
        if store.spaceID != LocalStore.anonymousSpace {
            Toggle("本次连接我的电脑", isOn: $useComputer).tint(DS.Palette.brass)
            if useComputer {
                Text("提交卷名、科目、日期、题号、修订题干、考点与失因。照片、原始识别文本和分数留在本机。")
                    .font(DS.Typography.caption)
            }
        }
    }

    private var hasDraft: Bool {
        draftOriginalImage != nil || draftAttemptImage != nil ||
        [draftEdited, draftOcrRaw, draftKnowledge].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func appendDraftEntry() {
        guard hasDraft else {
            GlobalToastCenter.shared.show("先填写考点、题干或拍一张题目")
            return
        }
        let origFile = draftOriginalImage.flatMap { reviewStore.saveImageAsset($0, prefix: "orig", png: false) }
        let sketchFile = draftSketchOverlay.flatMap { reviewStore.saveImageAsset($0, prefix: "sketch", png: true) }
        let attemptFile = draftAttemptImage.flatMap { reviewStore.saveImageAsset($0, prefix: "attempt", png: false) }
        let entry = ReviewQuestionEntry(
            id: UUID().uuidString.lowercased(),
            questionNo: draftQuestionNo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "第 \(entries.count + 1) 题" : draftQuestionNo,
            knowledgeTag: draftKnowledge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? subject : draftKnowledge,
            outcome: draftOutcome,
            reasons: Array(draftReasons),
            originalImageFile: origFile,
            ocrRawText: draftOcrRaw,
            editedText: draftEdited,
            sketchOverlayFile: sketchFile,
            userAttemptImageFile: attemptFile,
            standardSolutionText: draftSolution,
            mastery: .unverified
        )
        entries.append(entry)
        draftQuestionNo = "第 \(entries.count + 1) 题"
        draftKnowledge = ""
        draftReasons = []
        draftOutcome = .wrong
        draftOcrRaw = ""
        draftEdited = ""
        draftSolution = ""
        draftOriginalImage = nil
        draftSketchOverlay = nil
        draftAttemptImage = nil
        GlobalToastCenter.shared.show("已添加 1 道复盘题（原图/OCR/修订独立留档）")
    }

    private func saveSessionAndMoveToStep3() {
        if hasDraft { appendDraftEntry() }
        guard !entries.isEmpty else {
            GlobalToastCenter.shared.show("请先录入至少一道题或一个薄弱考点")
            stepIndex = 1
            return
        }
        busy = true
        Task {
            let sess = await reviewStore.upsertSession(
                title: examTitle,
                subject: subject,
                examDate: examDate,
                scoreText: scoreText,
                entries: entries, space: store.spaceID, useComputer: useComputer,
                sync: sync
            )
            if currentSession?.id != sess.id || currentSession?.entries != sess.entries { currentPack = nil }
            currentSession = sess
            variantQuestions = []
            busy = false
            GlobalToastCenter.shared.show(sess.syncedToNode ? "电脑已接收本场复盘" : (useComputer ? "电脑未确认，本机已保存。返回上一步可重试" : "已保存在本机"))
            stepIndex = 2
        }
    }

    private func generatePackNow() {
        guard let session = currentSession, session.ownerSpace == store.spaceID else {
            stepIndex = 1
            GlobalToastCenter.shared.show("先保存本次复盘")
            return
        }
        busy = true
        Task {
            let pack = await reviewStore.generateTargetShortPack(
                session: session, targetMinutes: 18, useComputer: useComputer, sync: sync)
            busy = false
            guard let pack, pack.ownerSpace == store.spaceID else {
                GlobalToastCenter.shared.show("没有可用的\(subject)题目，请更新题库或打印本场错题册")
                return
            }
            currentPack = pack
            variantQuestions = []
            let origin = pack.source == "node-core-approved" ? "电脑已审核" : "本机同科"
            GlobalToastCenter.shared.show("\(origin) · \(pack.items.count) 题 · 约 \(pack.totalMinutes) 分钟")
        }
    }

    private func exportMistakeBooklet() {
        guard let sess = currentSession, sess.ownerSpace == store.spaceID else { return }
        if let url = reviewStore.buildMistakeBookletPDF(session: sess, desensitized: desensitizedPrint) {
            exportedPDFURL = url
            GlobalToastCenter.shared.show("A4 个人错题小册子已生成（\(desensitizedPrint ? "脱敏版" : "完整版")）")
        }
    }

    private func findRelatedQuestions() {
        let tags = Set(entries.map { $0.knowledgeTag.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && $0 != subject })
        guard !tags.isEmpty else {
            GlobalToastCenter.shared.show("先填具体考点，例如牛顿第二定律")
            return
        }
        func normalized(_ text: String) -> String { text.filter { !$0.isWhitespace } }
        let inPack = currentPack?.items ?? []
        var usedIDs = Set(inPack.map(\.id))
        usedIDs.formUnion(variantQuestions.map(\.id))
        var usedStems = Set(inPack.map { normalized($0.stem) })
        for entry in entries {
            usedStems.insert(normalized(entry.editedText))
            usedStems.insert(normalized(entry.ocrRawText))
        }
        var found: [ExamQuestion] = []
        for question in LocalExamBank.shared.questions(subject: subject) {
            let stem = normalized(question.stem)
            guard !stem.isEmpty, !question.id.isEmpty, !usedIDs.contains(question.id),
                  let answer = question.answer, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  question.knowledge.contains(where: { key in tags.contains(where: { key.contains($0) }) }),
                  usedStems.insert(stem).inserted else { continue }
            usedIDs.insert(question.id)
            found.append(question)
            if found.count == 2 { break }
        }
        if found.isEmpty {
            GlobalToastCenter.shared.show("本机没有更多同考点题目，可以先打印本场错题册")
        } else {
            variantQuestions = found
        }
    }
}
