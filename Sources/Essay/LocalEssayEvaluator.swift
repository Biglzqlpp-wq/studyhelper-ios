import Foundation

/// 手机端零依赖离线快评引擎（飞行模式 <0.05s 出区间报告，与 Windows 服务端 v1.2 同口径）
enum LocalEssayEvaluator {
    static func evaluate(kind: EssayKind, prompt: String, text: String) -> EssayEntry {
        let clean = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let paragraphs = clean.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let sentences = splitSentences(clean)
        let count = kind.count(in: clean)
        let target = kind.targetCount
        let step = kind == .chinese ? 50 : 5
        let tol = kind == .chinese ? 0 : (kind == .englishApplication ? 10 : 15)
        let shortage = max(0, (target - tol) - count)
        let wordDed = shortage > 0 ? min(10, Int(ceil(Double(shortage) / Double(step)))) : 0
        var extraDed = 0

        var issues: [EssayIssue] = []
        var strengths: [String] = []
        var strategy: [String] = []
        var tags: [String] = []
        var dims: [EssayDimension] = []

        func addIssue(idx: Int, type: String, sev: String, title: String, exp: String, upg: String, tag: String) {
            let safeIdx = max(0, min(max(0, sentences.count - 1), idx))
            let sent = sentences.isEmpty ? clean : sentences[safeIdx]
            let q = String(sent.prefix(180))
            if !tag.isEmpty { tags.append(tag) }
            issues.append(EssayIssue(
                sentenceIndex: safeIdx + 1, sentence: sent, quote: q, type: type, severity: sev,
                title: "[疑似问题，建议复核] " + title, explanation: exp, upgraded: upg,
                issueId: "loc-\(safeIdx + 1)-\(type)-\(abs(q.hashValue) % 99999)", tagId: tag, suspected: true
            ))
        }

        if kind == .chinese {
            let hasTitle = paragraphs.count >= 2 && paragraphs[0].count >= 2 && paragraphs[0].count <= 26 && !paragraphs[0].hasSuffix("。") && !paragraphs[0].hasSuffix("！")
            let bodyParas = hasTitle ? Array(paragraphs.dropFirst()) : paragraphs
            if !hasTitle {
                extraDed = 2
                addIssue(idx: 0, type: "format", sev: "high", title: "疑似缺少作文标题",
                         exp: "首行未检测到独立标题（按全国卷口径缺标题扣 2 分）；若首行即为标题请人工复核。",
                         upg: "在首行独立拟定紧扣材料立意的标题（6–16 字）。", tag: "cn.task.missing-title")
            } else {
                strengths.append("具备独立标题，篇章基本格式完整。")
            }
            let pCount = bodyParas.count
            if pCount < 4 {
                addIssue(idx: 0, type: "cohesion", sev: "medium", title: "自然段偏少，层次感不足",
                         exp: "正文仅 \(pCount) 段，建议 5–7 段清晰呈现引论、分论点与结论。",
                         upg: "将核心论证拆分为 2–3 个清晰分论点段，段首亮明观点。", tag: "cn.structure.unbalanced")
            } else if pCount <= 8 {
                strengths.append("正文共 \(pCount) 段，篇章结构较清晰。")
            }

            let exHits = countMatches(clean, "(例如|譬如|正如|昔日|回望|纵观|反观|试看|樊锦诗|南仁东|袁隆平|钱学森|屠呦呦|黄文秀|张桂梅|《[^》]{1,16}》|“[^”]{5,30}”)")
            let anHits = countMatches(clean, "(由此可见|之所以|正是因为|这不仅|换言之|从本质上看|归根结底|究其原因|意味着|折射出|诚然|然而)")
            let isNarrative = countMatches(clean, "(那天|记得|那年|傍晚|笑着说|轻轻地|眼泪|转身|窗外|外婆|母亲)") >= 4 && anHits < 2

            if !isNarrative {
                if exHits >= 2 && anHits < 2 {
                    addIssue(idx: sentences.count / 2, type: "logic", sev: "high", title: "疑似「例后缺分析」论证断层",
                             exp: "检测到 \(exHits) 处事例/引用信号，但因果剖析连接仅 \(anHits) 处。",
                             upg: "在事例后补充 2 句因果分析，建立事例与分论点的逻辑联系。", tag: "cn.argument.no-analysis")
                } else if exHits == 0 && count >= 300 {
                    addIssue(idx: sentences.count / 3, type: "content", sev: "medium", title: "论据信号偏少",
                             exp: "未检测到明显的人物事例或名言引用，论证略显空泛。",
                             upg: "补充 1–2 个紧扣分论点的典型事例并展开分析。", tag: "cn.material.stacking")
                } else if exHits >= 2 && anHits >= 2 {
                    strengths.append("论据与剖析信号较完整（事例 \(exHits) 处，剖析 \(anHits) 处）。")
                }
            } else {
                strengths.append("识别为记叙文体裁，已按叙事描写口径评估。")
            }

            if countMatches(clean, "(通过[^。！？]{2,20}使|由于[^。！？]{2,20}让|原因是因为|切忌不要)") > 0 {
                addIssue(idx: 0, type: "language", sev: "medium", title: "疑似高频语病句式",
                         exp: "命中「通过…使… / 原因是因为 / 切忌不要」等常见语病结构。",
                         upg: "删去多余介词或重复否定词，保留唯一明确主语。", tag: "cn.language.grammar-suspect")
            }

            let lenF = min(1.0, Double(count) / Double(target))
            let cMid = Int(round(10.5 + 4.5 * lenF))
            let eMid = Int(round(11.0 + 3.5 * lenF + (pCount >= 5 ? 1.2 : -1.0)))
            let dMid = Int(round(10.0 + 3.5 * lenF + min(2.5, Double(exHits + anHits) * 0.4)))
            dims = [
                makeDim("content", "内容", cMid, 20, 2, sentences.first ?? "", ["格数=\(count)/\(target)", "文体=\(isNarrative ? "记叙" : "议论")"]),
                makeDim("expression", "表达", eMid, 20, 2, sentences.last ?? "", ["段数=\(pCount)"]),
                makeDim("development", "发展", dMid, 20, 2, sentences[safe: sentences.count / 2] ?? "", ["事例=\(exHits)", "剖析=\(anHits)"])
            ]
        } else if kind == .englishApplication {
            let hasG = countMatches(clean, "(?im)^\\s*(Dear|Hello|Hi|Ladies and Gentlemen)") > 0
            let hasS = countMatches(clean, "(?im)(Yours|Sincerely|Best wishes|Looking forward)") > 0
            if !hasG || !hasS {
                addIssue(idx: 0, type: "format", sev: "medium", title: "应用文书信格式可能不完整",
                         exp: "未检测到完整称呼或落款，请核对体裁规范。",
                         upg: "补全 Dear ... 称呼与 Yours sincerely 结尾落款。", tag: "en.app.format-incomplete")
            } else {
                strengths.append("应用文称呼与落款格式完整。")
            }
            if countMatches(clean, "(?i)(\\balthough\\b[^.!?]{1,80}\\bbut\\b|\\bbecause\\b[^.!?]{1,80}\\bso\\b|\\bthere\\s+(have|has|had)\\b)") > 0 {
                addIssue(idx: 0, type: "language", sev: "high", title: "疑似中式英语语法结构",
                         exp: "命中 although…but / because…so / there have 等高频中式句式。",
                         upg: "删除多余连词或改用 there is/are 标准句型。", tag: "en.app.chinglish-suspect")
            }
            let lenF = min(1.0, Double(count) / Double(target))
            dims = [
                makeDim("content", "内容要点", Int(round(2.5 + 1.8 * lenF)), 5, 1, sentences.first ?? "", ["词数=\(count)/\(target)"]),
                makeDim("language", "语言运用", Int(round(2.5 + 1.5 * lenF - (issues.isEmpty ? 0 : 0.6))), 5, 1, sentences[safe: 1] ?? "", ["规则命中=\(issues.count)"]),
                makeDim("structure", "篇章结构", Int(round(2.6 + 1.4 * lenF + (hasG && hasS ? 0.5 : -0.4))), 5, 1, sentences.last ?? "", ["格式=\(hasG && hasS ? "完整" : "待核对")"])
            ]
        } else {
            let pCount = paragraphs.count
            if pCount < 2 {
                addIssue(idx: 0, type: "format", sev: "high", title: "未按要求分成两段续写",
                         exp: "读后续写需严格承接两段段首句分两段推进。",
                         upg: "拆分为两段，每段约 75–90 词。", tag: "en.cont.paragraph-unbalanced")
            } else {
                strengths.append("已按要求分两段展开续写。")
            }
            let lenF = min(1.0, Double(count) / Double(target))
            dims = [
                makeDim("content", "内容质量", Int(round(5.0 + 3.2 * lenF)), 10, 1, sentences.first ?? "", ["词数=\(count)/\(target)"]),
                makeDim("language", "语言表达", Int(round(5.0 + 3.0 * lenF)), 10, 1, sentences[safe: 1] ?? "", ["句数=\(sentences.count)"]),
                makeDim("paragraph", "段落衔接", Int(round(2.5 + 1.5 * lenF + (pCount >= 2 ? 0.5 : -0.8))), 5, 1, sentences.last ?? "", ["段数=\(pCount)"])
            ]
        }

        let subLow = dims.reduce(0) { $0 + ($1.scoreLow ?? $1.score) }
        let subHigh = dims.reduce(0) { $0 + ($1.scoreHigh ?? $1.score) }
        let subMid = dims.reduce(0) { $0 + $1.score }
        let ded = wordDed + extraDed
        let sLow = max(0, subLow - ded)
        let sHigh = max(sLow, subHigh - ded)
        let total = (sLow + sHigh) / 2
        let maxScore = Int(kind.mark) ?? 60

        if issues.isEmpty, let first = sentences.first {
            issues.append(EssayIssue(
                sentenceIndex: 1, sentence: first, quote: String(first.prefix(160)), type: "content", severity: "low",
                title: "[疑似问题，建议复核] 本地快评未检出明显硬伤",
                explanation: "篇幅与基本结构达标；深层立意与论证细节可在连上电脑后补跑离线深评或在线批改。",
                upgraded: "围绕核心观点检查每段论据与剖析的衔接。", issueId: "loc-clean", tagId: "", suspected: true
            ))
        }
        if strengths.isEmpty { strengths.append("已完成手机端离线快评，基础结构与字数指标已核验。") }
        if strategy.isEmpty {
            strategy.append("先逐项核对标有「疑似问题」的原句，采纳修改稿后可再次本地快评。")
            strategy.append("连上家里电脑服务后可一键升级「电脑离线深评（qwen2.5:1.5b）」或「在线 AI 批改」。")
        }
        var warnings = ["离线评审 · 区间估分 \(sLow)–\(sHigh) · 非正式阅卷（iPhone 端侧规则快评，0 Token）。"]
        if wordDed > 0 { warnings.append("字数扣分：当前 \(count)\(kind.unit)，不足目标 \(target)\(kind.unit)，扣 \(wordDed) 分。") }
        if extraDed > 0 { warnings.append("格式扣分：疑似缺少标题，暂扣 \(extraDed) 分。") }

        let now = EssayDate.stamp()
        let report = EssayReport(
            overallBand: band(Double(total) / Double(max(1, maxScore))),
            subtotal: subMid, deduction: ded, total: total, maxScore: maxScore,
            dimensions: dims, issues: Array(issues.prefix(8)), strengths: Array(strengths.prefix(4)),
            strategy: Array(strategy.prefix(4)),
            summary: "手机端离线快评完成：约 \(count)\(kind.unit)，保形区间 \(sLow)–\(sHigh)/\(maxScore) 分（中点 \(total) 分，扣分 \(ded) 分）。",
            warnings: warnings, count: count, targetCount: target,
            evaluationSource: "offline-quick", scoreLow: sLow, scoreHigh: sHigh,
            personalBaseline: nil, suspectedTags: Array(Set(tags))
        )
        let titleSrc = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? clean : prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return EssayEntry(
            id: "ios-" + UUID().uuidString.prefix(12).lowercased(),
            kind: kind.rawValue, kindLabel: kind.shortTitle,
            title: String(titleSrc.prefix(30)),
            createdAt: now, prompt: prompt, text: clean,
            rubric: "全国卷参考口径·离线快评区间", report: report,
            model: "ios-local-rules-v1", clientID: nil,
            updatedAtValue: now, primarySource: "offline-quick", consistency: nil, revisions: []
        )
    }

    private static func makeDim(_ key: String, _ title: String, _ mid: Int, _ mx: Int, _ hw: Int, _ ev: String, _ tf: [String]) -> EssayDimension {
        let lo = max(0, min(mx, mid - hw))
        let hi = max(lo, min(mx, mid + hw))
        let m = (lo + hi) / 2
        return EssayDimension(
            key: key, title: title, score: m, maxScore: mx,
            band: band(Double(m) / Double(max(1, mx))),
            evidence: ev.isEmpty ? "基于全文结构与字数特征生成区间估计。" : String(ev.prefix(200)),
            scoreLow: lo, scoreHigh: hi, topFeatures: tf
        )
    }

    private static func band(_ r: Double) -> String {
        if r >= 0.8 { return "一档" }
        if r >= 0.6 { return "二档" }
        if r >= 0.4 { return "三档" }
        if r >= 0.2 { return "四档" }
        return "五档"
    }

    private static func splitSentences(_ text: String) -> [String] {
        let pattern = "(?<=[。！？!?；;])|(?<=[.!?])\\s+|\\n+"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [text] }
        let ns = text as NSString
        var out: [String] = []
        var last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let sub = ns.substring(with: NSRange(location: last, length: m.range.location - last)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sub.isEmpty { out.append(sub) }
            last = m.range.location + m.range.length
        }
        if last < ns.length {
            let tail = ns.substring(from: last).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty { out.append(tail) }
        }
        return out.isEmpty ? [text] : out
    }

    private static func countMatches(_ text: String, _ pattern: String) -> Int {
        (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }
}

private extension Array {
    subscript(safe idx: Int) -> Element? {
        indices.contains(idx) ? self[idx] : nil
    }
}
