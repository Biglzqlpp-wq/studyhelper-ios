import PhotosUI
import SwiftUI
import UIKit

/// Today OS 3.0 考后四步复盘主工作台：
/// Step 1 拍卷三留档（原图/OCR/人工修订 + 指尖涂鸦 + Live Text 划词 + 无线传电脑）
/// Step 2 标错题/蒙对/过程错与多维失因（同卷幂等保存 + 滑动对比镜 + 红膜抽背）
/// Step 3 一键生成 15-20 分钟 approved 靶向短卷 & A4 错题小册子（支持脱敏开关 + AirPrint/分享）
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
    @State private var draftQuestionNo: String = "第 12 题"
    @State private var draftKnowledge: String = "导数与极值"
    @State private var draftOutcome: ReviewOutcomeKind = .wrong
    @State private var draftReasons: Set<ReviewReasonTag> = [.reading]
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
    @State private var exportedPDFURL: URL?
    @State private var busy = false
    // #5 错题换皮同母题（强标 AI 变式，0 污染 approved 官方题库）
    @State private var variantQuestions: [(label: String, stem: String, trap: String)] = []
    @State private var variantBusy = false

    var body: some View {
        LSPage(no: "REV", en: "EXAM V3", title: "考后四步复盘",
               subtitle: "拍卷留档 → 标失因 → 出 18 分钟 A4 短卷 → 回填四阶掌握证据。",
               sideTop: "STEP \(stepIndex + 1)/4", sideBottom: subject, back: true) {

            FlowStepHeader(
                steps: ["拍卷留档", "标多维失因", "出18分短卷", "回填掌握"],
                currentIndex: stepIndex,
                accent: DS.Palette.accent
            ) { idx in
                stepIndex = idx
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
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
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "SESSION · 场次信息（同卷幂等）", tag: subject)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(subjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    subject = sub
                                    if examTitle.hasSuffix("考后复盘") {
                                        examTitle = "\(sub)考后复盘"
                                    }
                                }
                                .font(.system(size: 12, weight: subject == sub ? .bold : .medium))
                                .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }

                    TextField("考试名称（如：12月数学月考）", text: $examTitle)
                        .font(DS.Typography.body)
                        .padding(10)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    HStack(spacing: 8) {
                        TextField("日期 YYYY-MM-DD", text: $examDate)
                            .font(DS.Typography.caption)
                            .padding(10)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("考分（可选，脱敏打印会隐藏）", text: $scoreText)
                            .font(DS.Typography.caption)
                            .padding(10)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }

            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "THREE ARCHIVES · 原图 + OCR + 人工修订", tag: draftOriginalImage != nil ? "已留原图" : "待拍")

                    HStack(spacing: 8) {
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
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                        }

                        Button {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .wirelessScanner
                        } label: {
                            Image(systemName: "desktopcomputer.and.arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DS.Palette.brass)
                                .frame(width: 44, height: 44)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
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

                        HStack(spacing: 8) {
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
                        .padding(8)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Step 2: 标错题/蒙对/过程错 + 多维失因 + 滑动对比镜 + 红膜抽背

    private var step2TagAndCompareView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "DIAGNOSIS · 真实失因多选标注", tag: "已录 \(entries.count) 题")

                    HStack(spacing: 8) {
                        TextField("题号（如 第12题）", text: $draftQuestionNo)
                            .font(DS.Typography.body)
                            .padding(10)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("薄弱考点（如 导数极值）", text: $draftKnowledge)
                            .font(DS.Typography.body)
                            .padding(10)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    // 错题 / 蒙对 / 过程错
                    HStack(spacing: 8) {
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
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(ReviewReasonTag.allCases) { tag in
                            let selected = draftReasons.contains(tag)
                            Button {
                                DSHaptics.tap()
                                if selected { draftReasons.remove(tag) } else { draftReasons.insert(tag) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 12))
                                    Text(tag.rawValue)
                                        .font(DS.Typography.caption)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(selected ? DS.Palette.brass : DS.Palette.text2)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 38)
                                .background(selected ? DS.Palette.brass.opacity(0.14) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(selected ? DS.Palette.brass.opacity(0.6) : DS.Palette.separator, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    TextField("标准解答关键步骤（供对比镜与红膜抽背）", text: $draftSolution)
                        .font(DS.Typography.body)
                        .padding(10)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    HStack(spacing: 8) {
                        PhotosPicker(selection: $attemptPickerItems, maxSelectionCount: 1, matching: .images) {
                            Label(draftAttemptImage == nil ? "拍我的手写过程(对比镜)" : "已传手写过程", systemImage: "rectangle.split.2x1")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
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
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "LIST · 本场待复盘清单", tag: "\(entries.count) 题")
                        ForEach(entries) { e in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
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
                                        .font(.system(size: 13))
                                        .foregroundStyle(DS.Palette.text4)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Step 3: 生成 15-20 分钟 approved 靶向短卷 + A4 错题册 + 脱敏打印

    private var step3PackAndPrintView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "APPROVED PACK · 18 分钟靶向短卷", tag: "0 PENDING LEAK")
                    Text("只从已审核（approved）题库按本次失因与薄弱考点抽题，控制在 15–20 分钟内，避免题海轰炸。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    Toggle(isOn: $desensitizedPrint) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("脱敏打印 / 分享模式")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Text("发给打印店或同学时自动抹掉姓名、考分与个人失因备注。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    }
                    .tint(DS.Palette.brass)

                    HStack(spacing: 8) {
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
                        generateSkinSwapVariants()
                    } label: {
                        Label(variantBusy ? "生成换皮同母题中…" : "生成 2 道「换皮同母题」（防背答案）", systemImage: "arrow.triangle.2.circlepath")
                            .font(DS.Typography.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(variantBusy)
                }
            }

            if !variantQuestions.isEmpty {
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "AI VARIANT · 换皮同母题（3 天后独立重做才销错）", tag: "不入官方库")
                        ForEach(Array(variantQuestions.enumerated()), id: \.offset) { _, v in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(v.label)
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.warning)
                                Text(v.stem)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                Text(v.trap)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.warning.opacity(0.4), lineWidth: 1))
                        }
                    }
                }
            }

            if let pack = currentPack ?? reviewStore.generatedPacks.first {
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        LSCardHeader(kicker: pack.source == "node-core-approved" ? "PC SQLITE APPROVED" : "IOS OFFLINE APPROVED",
                                     tag: "约 \(pack.totalMinutes) 分钟")
                        Text(pack.title)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)

                        ForEach(Array(pack.items.enumerated()), id: \.element.id) { idx, q in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("第 \(idx + 1) 题 · \(q.typeLabel) · \(q.knowledge)（\(q.estimatedMinutes)m）")
                                    .font(DS.Typography.small.weight(.semibold))
                                    .foregroundStyle(DS.Palette.brass)
                                Text(q.stem)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineLimit(3)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }

                        HStack(spacing: 8) {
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
            let activePack = currentPack ?? reviewStore.generatedPacks.first
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    LSCardHeader(kicker: "EVIDENCE CHAIN · 四阶真实掌握回流", tag: "NO FAKE MASTERY")
                    Text("严守证据链：只有「独立做对 1 次」和「间隔独立稳固」才计入独立掌握；单纯看解析订正只记「已订正」，不污染薄弱诊断。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                }
            }

            if let pack = activePack {
                ForEach(pack.items) { item in
                    DSCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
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

                            HStack(spacing: 6) {
                                ForEach(MasteryEvidenceStage.allCases) { st in
                                    let on = item.mastery == st
                                    Button(st.shortBadge) {
                                        DSHaptics.tap()
                                        Task {
                                            await reviewStore.recordMasteryEvidence(
                                                packID: pack.id,
                                                itemID: item.id,
                                                stage: st,
                                                sync: sync
                                            )
                                            if let refreshed = reviewStore.generatedPacks.first(where: { $0.id == pack.id }) {
                                                currentPack = refreshed
                                            }
                                            GlobalToastCenter.shared.show("已回填证据：\(st.label)")
                                        }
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
                DSCard(padding: 14) {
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
            case 1: return "保存本场复盘 → 出 18 分短卷"
            case 2: return "下一步：回填四阶掌握证据"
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
                    stepIndex = 3
                default:
                    GeminiPetStore.shared.notifyLearningEvent(kind: "review_done", detail: "\(subject)考后复盘完成")
                    GlobalToastCenter.shared.show("考后复盘已闭环，掌握证据已同步沉淀")
                    stepIndex = 0
                }
            },
            secondaryTitle: stepIndex > 0 ? "上一步" : nil,
            secondaryAction: stepIndex > 0 ? { stepIndex -= 1 } : nil
        )
    }

    // MARK: - 逻辑动作

    private func appendDraftEntry() {
        let origFile = draftOriginalImage.flatMap { reviewStore.saveImageAsset($0, prefix: "orig", png: false) }
        let sketchFile = draftSketchOverlay.flatMap { reviewStore.saveImageAsset($0, prefix: "sketch", png: true) }
        let attemptFile = draftAttemptImage.flatMap { reviewStore.saveImageAsset($0, prefix: "attempt", png: false) }
        let entry = ReviewQuestionEntry(
            id: UUID().uuidString.lowercased(),
            questionNo: draftQuestionNo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "第 \(entries.count + 1) 题" : draftQuestionNo,
            knowledgeTag: draftKnowledge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? subject : draftKnowledge,
            outcome: draftOutcome,
            reasons: draftReasons.isEmpty ? [.reading] : Array(draftReasons),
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
        draftOcrRaw = ""
        draftEdited = ""
        draftSolution = ""
        draftOriginalImage = nil
        draftSketchOverlay = nil
        draftAttemptImage = nil
        GlobalToastCenter.shared.show("已添加 1 道复盘题（原图/OCR/修订独立留档）")
    }

    private func saveSessionAndMoveToStep3() {
        if entries.isEmpty && (!draftEdited.isEmpty || draftOriginalImage != nil || !draftKnowledge.isEmpty) {
            appendDraftEntry()
        }
        busy = true
        Task {
            let sess = await reviewStore.upsertSession(
                title: examTitle,
                subject: subject,
                examDate: examDate,
                scoreText: scoreText,
                entries: entries,
                sync: sync
            )
            currentSession = sess
            busy = false
            GlobalToastCenter.shared.show(sess.syncedToNode ? "复盘已幂等同步至电脑 SQLite WAL" : "复盘已保存在本机（电脑离线）")
            stepIndex = 2
        }
    }

    private func generatePackNow() {
        busy = true
        Task {
            let sess: ExamReviewSessionV3
            if let existing = currentSession {
                sess = existing
            } else {
                sess = await reviewStore.upsertSession(
                    title: examTitle,
                    subject: subject,
                    examDate: examDate,
                    scoreText: scoreText,
                    entries: entries,
                    sync: sync
                )
                currentSession = sess
            }
            let pack = await reviewStore.generateTargetShortPack(session: sess, targetMinutes: 18, sync: sync)
            currentPack = pack
            busy = false
            GlobalToastCenter.shared.show("已生成 \(pack.items.count) 题（约 \(pack.totalMinutes) 分钟）已审短卷")
        }
    }

    private func exportMistakeBooklet() {
        guard let sess = currentSession ?? reviewStore.sessions.first else { return }
        if let url = reviewStore.buildMistakeBookletPDF(session: sess, desensitized: desensitizedPrint) {
            exportedPDFURL = url
            GlobalToastCenter.shared.show("A4 个人错题小册子已生成（\(desensitizedPrint ? "脱敏版" : "完整版")）")
        }
    }

    /// #5 针对本场错题生成 2 道换皮同母题（强标 AI 变式，0 污染 approved 官方题库）。
    private func generateSkinSwapVariants() {
        variantBusy = true
        let sampleEntry = entries.first ?? currentSession?.entries.first
        let kp = sampleEntry?.knowledgeTag ?? draftKnowledge
        let stem = sampleEntry?.editedText.isEmpty == false ? (sampleEntry?.editedText ?? "") : draftEdited
        let reasons = sampleEntry?.reasons.map(\.rawValue) ?? ["审题与边界条件"]
        Task {
            let body: [String: Any] = [
                "subject": subject,
                "knowledge": kp,
                "originalStem": stem,
                "errorReasons": reasons
            ]
            if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/practical/variant-questions", body: body, sync: sync, timeout: 6),
               (res["ok"] as? Bool) == true,
               let raw = res["variants"] as? [[String: Any]], !raw.isEmpty {
                variantQuestions = raw.map {
                    (
                        label: ($0["label"] as? String) ?? "换皮变式",
                        stem: ($0["stem"] as? String) ?? "",
                        trap: ($0["keyTrap"] as? String) ?? ""
                    )
                }
            } else {
                variantQuestions = [
                    (
                        label: "换皮变式 1（改系数 / 换问法 · 本机离线）",
                        stem: "【\(subject)·\(kp)】保持原母题核心模型，将参数系数加倍并把“最大值”改为求“最小值”，写出完整定义域与推导步骤。",
                        trap: "重点避开「\(reasons.first ?? "边界漏讨论")」，3 天后独立完成才算真掌握。"
                    ),
                    (
                        label: "换皮变式 2（已知与结论互换 · 本机离线）",
                        stem: "【\(subject)·\(kp) 逆向变式】若给定最终结论成立，反求参数的完整取值范围并单独检验临界等号。",
                        trap: "彻底检验是否真懂模型而非背诵选项。"
                    )
                ]
            }
            variantBusy = false
            GlobalToastCenter.shared.show("已生成 2 道换皮同母题（标注 AI 变式，绝不混入官方库）")
        }
    }
}
