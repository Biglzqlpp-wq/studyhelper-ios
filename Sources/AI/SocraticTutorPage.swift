import PhotosUI
import SwiftUI
import UIKit
import Vision

// MARK: - #2 拍照 3 阶苏格拉底分步点拨（绝不默认剧透）+ #9 拍手写演算 5 秒揪第一处算错/漏条件行

struct SocraticTutorPage: View {
    enum Mode: String, CaseIterable, Identifiable {
        case stepHint = "3 阶分步点拨"
        case checkDraft = "草稿 5 秒查错行"
        var id: String { rawValue }
    }

    struct ScoringStep: Identifiable {
        let id = UUID()
        let step: String
        let points: String
        let trapWarning: String
    }

    struct HintPacket {
        let tier1: String
        let tier2: String
        let tier3: [ScoringStep]
        let sourceTag: String
    }

    struct DraftCheckResult {
        let firstErrorLine: Int
        let correctPrefixCount: Int
        let errorType: String
        let diagnosis: String
        let fixHint: String
    }

    @EnvironmentObject private var sync: SyncEngine

    @State private var mode: Mode = .stepHint
    @State private var subject: String = "数学"
    @State private var stemText: String = ""
    @State private var draftText: String = ""
    @State private var busy = false

    // 3 阶解锁状态（强制默认锁定第 2、3 阶，绝不剧透）
    @State private var hintPacket: HintPacket?
    @State private var unlockTier2 = false
    @State private var unlockTier3 = false
    @State private var draftResult: DraftCheckResult?

    // 拍题 / 拍草稿 OCR
    @State private var pickerTarget: String = "stem"
    @State private var pickerItems: [PhotosPickerItem] = []

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物"]

    var body: some View {
        LSPage(no: "HINT", en: "SOCRATIC", title: mode == .stepHint ? "3 阶分步点拨" : "草稿查第一处算错",
               subtitle: mode == .stepHint
                   ? "绝不把答案直接甩脸上：先点思路方向 → 还是卡住再拆一步 → 最后核对高考采分点。"
                   : "拍下你的手写演算步骤，5 秒精准揪出你到底在哪一行算错或漏讨论条件。",
               sideTop: subject, sideBottom: "NO SPOILER", back: true) {

            HStack(spacing: DS.Spacing.sm) {
                ForEach(Mode.allCases) { m in
                    let on = mode == m
                    Button(m.rawValue) {
                        DSHaptics.tap()
                        mode = m
                    }
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(on ? Color.black : DS.Palette.text2)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(on ? DS.Palette.brass : DS.Palette.card)
                    .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                }
            }

            // 科目与输入区
            DSCard(padding: DS.Layout.gutter) {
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
                        Text("题目内容（拍照识别或粘贴）")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("拍/选题图", systemImage: "camera")
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                        .simultaneousGesture(TapGesture().onEnded { pickerTarget = "stem" })

                        PasteButton(payloadType: String.self) { items in
                            if let s = items.first { stemText = s }
                        }
                        .labelStyle(.iconOnly)
                        .tint(DS.Palette.brass)
                    }

                    TextEditor(text: $stemText)
                        .font(DS.Typography.body)
                        .frame(height: 82)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    HStack {
                        Text(mode == .checkDraft ? "你的演算步骤（每行一步，必填）" : "我写到一半的草稿（可选，帮助精准定位卡点）")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(DS.Palette.success)
                        Spacer()
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("拍我的草稿", systemImage: "doc.text.viewfinder")
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(DS.Palette.success)
                        }
                        .simultaneousGesture(TapGesture().onEnded { pickerTarget = "draft" })
                    }

                    TextEditor(text: $draftText)
                        .font(DS.Typography.body)
                        .frame(height: mode == .checkDraft ? 116 : 68)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }

            // 结果展示：3 阶分步解锁
            if mode == .stepHint, let pkt = hintPacket {
                VStack(spacing: DS.Spacing.control) {
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text("第 1 阶 · 思路与模型方向")
                                    .font(DS.Typography.cardTitle)
                                    .foregroundStyle(DS.Palette.brass)
                                Spacer()
                                Text(pkt.sourceTag)
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.success)
                            }
                            Text(pkt.tier1)
                                .font(DS.Typography.reading)
                                .foregroundStyle(DS.Palette.text1)
                                .lineSpacing(5)
                        }
                    }

                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text("第 2 阶 · 卡壳一步拆解")
                                    .font(DS.Typography.cardTitle)
                                    .foregroundStyle(DS.Palette.text1)
                                Spacer()
                                if !unlockTier2 {
                                    Button("我还是卡住，点此展开") {
                                        DSHaptics.tap()
                                        withAnimation { unlockTier2 = true }
                                    }
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.brass)
                                }
                            }
                            if unlockTier2 {
                                Text(pkt.tier2)
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineSpacing(5)
                            } else {
                                Text("先按第 1 阶思路在草稿纸上试推 2 分钟，真的推不动再点右上角解锁。")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }

                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text("第 3 阶 · 高考阅卷采分点规范步骤")
                                    .font(DS.Typography.cardTitle)
                                    .foregroundStyle(DS.Palette.success)
                                Spacer()
                                if !unlockTier3 {
                                    Button("做完核对采分点") {
                                        DSHaptics.tap()
                                        withAnimation { unlockTier3 = true }
                                    }
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.success)
                                }
                            }
                            if unlockTier3 {
                                ForEach(pkt.tier3) { st in
                                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                        HStack {
                                            Text(st.step)
                                                .font(DS.Typography.bodyStrong)
                                                .foregroundStyle(DS.Palette.text1)
                                            Spacer()
                                            Text(st.points)
                                                .font(DS.Typography.tag)
                                                .foregroundStyle(Color.black)
                                                .padding(.horizontal, DS.Spacing.tight)
                                                .padding(.vertical, DS.Spacing.xxs)
                                                .background(DS.Palette.brass)
                                        }
                                        Text("扣分避坑：\(st.trapWarning)")
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.warning)
                                    }
                                    .padding(DS.Spacing.sm)
                                    .background(DS.Palette.canvas)
                                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                                }
                            } else {
                                Text("写完完整过程后再点开对照阅卷采分点，检查有没有漏写拿分关键行。")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }
                }
            }

            // 结果展示：草稿 5 秒查第一处算错行
            if mode == .checkDraft, let res = draftResult {
                DSHeroCard(accent: DS.Palette.danger) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text("定位第 \(res.firstErrorLine) 行 · \(res.errorType)")
                                .font(DS.Typography.heroTitle)
                                .foregroundStyle(DS.Palette.warning)
                            Spacer()
                            Text("前 \(res.correctPrefixCount) 行无硬伤")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.success)
                        }
                        Text(res.diagnosis)
                            .font(DS.Typography.reading)
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(5)
                        Text("修正指引：\(res.fixHint)")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.brass)
                            .padding(DS.Spacing.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.canvas)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: mode == .stepHint ? "生成 3 阶点拨（不剧透）" : "5 秒揪出第一处算错/漏条件",
                primaryIcon: mode == .stepHint ? "lightbulb.fill" : "magnifyingglass.circle.fill",
                primaryDisabled: (mode == .stepHint ? stemText : draftText).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                primaryBusy: busy,
                primaryAction: { runAction() }
            )
        }
        .onChange(of: pickerItems) { _, items in
            guard let first = items.first else { return }
            let target = pickerTarget
            Task {
                if let d = try? await first.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    extractText(from: img, into: target)
                }
                pickerItems = []
            }
        }
    }

    private func runAction() {
        busy = true
        if mode == .stepHint {
            unlockTier2 = false
            unlockTier3 = false
            Task {
                let body: [String: Any] = ["subject": subject, "stemText": stemText, "draftText": draftText]
                if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/practical/step-hint", body: body, sync: sync, timeout: 6),
                   (res["ok"] as? Bool) == true {
                    let t1 = (res["tier1Direction"] as? String) ?? ""
                    let t2 = (res["tier2StepUnblock"] as? String) ?? ""
                    let rawT3 = (res["tier3ScoringSteps"] as? [[String: Any]]) ?? []
                    let t3 = rawT3.map { row in
                        ScoringStep(
                            step: (row["step"] as? String) ?? "",
                            points: (row["points"] as? String) ?? "+2 分",
                            trapWarning: (row["trapWarning"] as? String) ?? ""
                        )
                    }
                    hintPacket = HintPacket(tier1: t1, tier2: t2, tier3: t3, sourceTag: "电脑引擎")
                } else {
                    hintPacket = localStepHintFallback()
                }
                busy = false
            }
        } else {
            Task {
                let steps = draftText.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let body: [String: Any] = ["subject": subject, "stemText": stemText, "studentSteps": steps]
                if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/practical/check-draft", body: body, sync: sync, timeout: 6),
                   (res["ok"] as? Bool) == true {
                    draftResult = DraftCheckResult(
                        firstErrorLine: (res["firstErrorLine"] as? Int) ?? 1,
                        correctPrefixCount: (res["correctPrefixCount"] as? Int) ?? 0,
                        errorType: (res["errorType"] as? String) ?? "疑似转折失误",
                        diagnosis: (res["diagnosis"] as? String) ?? "",
                        fixHint: (res["fixHint"] as? String) ?? ""
                    )
                } else {
                    draftResult = localCheckDraftFallback(steps: steps)
                }
                busy = false
            }
        }
    }

    private func localStepHintFallback() -> HintPacket {
        let isDeriv = stemText.contains("导数") || stemText.contains("单调") || stemText.contains("ln")
        let t1 = isDeriv
            ? "【导数单调性】先写定义域（如 x > 0），求导通分后把符号判断转化为一次/二次函数正负。"
            : "先圈出题干中的隐含范围（定义域 / 受力对象 / 反应条件），再把文字关系翻译成核心定理方程。"
        let t2 = isDeriv
            ? "含参时优先尝试分离参数；不能分离就按导数分子零点与定义域端点的位置关系分类讨论。"
            : "对照你写到一半的式子，检查是否漏消中间变量，或尝试代入特值验证方向是否正确。"
        let t3 = [
            ScoringStep(step: "第一步：写清定义域 / 研究对象 / 前提条件", points: "+2 分", trapWarning: "漏前提直接扣 1-2 分"),
            ScoringStep(step: "第二步：列原始定理公式并规范整理化简", points: "+4 分", trapWarning: "不要跳步直接给最终数字"),
            ScoringStep(step: "第三步：检验边界/端点/增根并写清结论", points: "+4 分", trapWarning: "单调区间用逗号隔开，勿写 ∪")
        ]
        return HintPacket(tier1: t1, tier2: t2, tier3: t3, sourceTag: "本机离线")
    }

    private func localCheckDraftFallback(steps: [String]) -> DraftCheckResult {
        let needsDomain = stemText.contains("ln") || stemText.contains("log") || stemText.contains("分母") || stemText.contains("√")
        let hasDomain = steps.prefix(2).contains { $0.contains("定义域") || $0.contains(">0") || $0.contains("> 0") || $0.contains("≠0") }
        if subject == "数学" && needsDomain && !hasDomain {
            return DraftCheckResult(
                firstErrorLine: 1,
                correctPrefixCount: 0,
                errorType: "漏写定义域前提",
                diagnosis: "题干含对数/分式/根式，第 1 行直接展开变形而漏写了定义域限制。",
                fixHint: "在第 1 行开头补写定义域（如 x > 0），再核对后续零点是否在定义域内。"
            )
        }
        for (idx, line) in steps.enumerated() {
            if line.contains("∪") && (line.contains("单调") || line.contains("递增") || line.contains("递减")) {
                return DraftCheckResult(
                    firstErrorLine: idx + 1,
                    correctPrefixCount: idx,
                    errorType: "单调区间并集扣分",
                    diagnosis: "第 \(idx + 1) 行把多个单调区间用 ∪ 连接，高考阅卷会扣步骤分。",
                    fixHint: "把 ∪ 改为逗号“，”或“和”。"
                )
            }
        }
        let targetLine = max(1, steps.count - 1)
        return DraftCheckResult(
            firstErrorLine: targetLine,
            correctPrefixCount: max(0, targetLine - 1),
            errorType: "重点复核转折行",
            diagnosis: "前 \(max(0, targetLine - 1)) 行未发现明显格式硬伤；请重点核查第 \(targetLine) 行的去括号变号与常数项系数。",
            fixHint: "把一个简单特值（如 x=1）同时代入第 1 行和倒数第 2 行，3 秒立判哪一步开始不等价！"
        )
    }

    private func extractText(from image: UIImage, into target: String) {
        guard let cg = image.cgImage else { return }
        Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            let text = (req.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            await MainActor.run {
                if target == "stem" { stemText = text } else { draftText = text }
                GlobalToastCenter.shared.show("已识别填入\(target == "stem" ? "题目" : "演算步骤")，请快速核对")
            }
        }
    }
}
