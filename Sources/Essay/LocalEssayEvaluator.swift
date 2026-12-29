import Foundation

/// 仅检查能在原文中核验的问题，绝不根据词频反推作文分数。
enum LocalEssayEvaluator {
    static func evaluate(kind: EssayKind, prompt: String, text: String) -> EssayEntry {
        let clean = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let paragraphs = clean.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let sentences = splitSentences(clean)
        let count = kind.count(in: clean)
        let target = kind.targetCount
        var issues: [EssayIssue] = []
        let maxScore = Int(kind.mark) ?? 60
        func flag(_ index:Int, _ tag:String, _ title:String, _ why:String) {
            guard sentences.indices.contains(index), issues.count < 10 else {return}
            let sentence=sentences[index]
            issues.append(EssayIssue(sentenceIndex:index+1, sentence:sentence,
                quote:String(sentence.prefix(180)), type:"structure",severity:"medium",
                title:title, explanation:why, upgraded:"",
                issueId:"loc-\(index+1)-\(tag)",tagId:tag,suspected:true))
        }
        if kind == .englishContinuation && paragraphs.count != 2 {
            flag(0,"paragraphs","目前分成 \(paragraphs.count) 段","按题面两个段首核对分段。拍照稿先合并误换行。")
        }
        if kind == .chinese && paragraphs.count == 1 && count > 300 {
            flag(0,"flow","全文只有一段","先检查识别时是否丢失换行，再标出观点、论据和回应题意的分界。")
        }
        if kind == .englishApplication, let first = paragraphs.first,
           first.range(of:#"(?i)^dear\b"#,options:.regularExpression) != nil,
           first.range(of:#"[,，:：]"#,options:.regularExpression) == nil {
            flag(0,"address","检查信函称呼","称呼行末通常用逗号或冒号。题面有固定格式时按题面。")
        }
        let pairs:[(Character,Character)] = [("（","）"),("(",")"),("《","》"),("“","”"),("【","】"),("‘","’")]
        for (left,right) in pairs where clean.contains(left) || clean.contains(right) {
            var unclosed=[Int]()
            var stray:Int?
            for (index,line) in sentences.enumerated() {
                for char in line {
                    if char == left {unclosed.append(index)}
                    if char == right && unclosed.popLast() == nil && stray == nil {stray=index}
                }
            }
            if let issue=stray ?? unclosed.first {
                flag(issue,"pair-\(left)","检查 \(left)\(right) 的配对","未找到对应的另一半。先看是否混用了中英文符号或跨段引用。")
            }
        }
        let checks:[(String,String,String,String)] = [
            (#"[，,]{2}|。{2}|；{2}|、、|：："#,"point","相邻标点重复","核对输入和扫描结果，确认停顿处只保留需要的标点。"),
            (#"(?i)\b(the|of|to|is|and|in|a|for|on|at)\s+\1\b"#,"repeat","相邻功能词重复","朗读原句，检查是否多写了一次。刻意的引用可保留。"),
            (#"(?i)\b(he|she|it)\s+(are)\b|\b(they|we)\s+is\b"#,"verb","检查主谓一致","先找出主语，再核对 be 动词的形式，引用原话时保留语境。"),
            (#"\b[A-Za-z]{3,}\s+[,.!?](?=\s|$)"#,"space","标点前有空格","英文逗号和句末符号通常紧贴前词。"),
            (#"[\uFFFD]|(?:_{3,}|\[\s*\])"#,"missing","可能有漏字或识别空位","对照原稿确认，有意保留的填空可以忽略。")
        ]
        for (rule,key,label,why) in checks {
            guard let pattern=try? NSRegularExpression(pattern:rule) else {continue}
            if let i=sentences.firstIndex(where:{pattern.firstMatch(in:$0,range:NSRange($0.startIndex...,in:$0)) != nil}) {
                flag(i,key,label,why)
            }
        }
        if let last=sentences.last, kind != .englishApplication, last.count>8,
           last.range(of:#"[。！？.!?…][”’」』）)]*$"#,options:.regularExpression)==nil {
            flag(sentences.count-1,"end","检查文章结尾","最后一句没有常见句末标点，请核对是否漏拍、漏写或有意留白。")
        }
        let strategy:[String]
        switch kind {
        case .chinese:
            strategy=["圈出材料的限制词，用一句话回应它。","遮住事例，检查该段是否仍然说清了理由。"]
        case .englishApplication:
            strategy=["对照题干逐项勾出目的、关键信息和期待的回应。","检查人称、时间和称呼是否符合收信人身份。"]
        case .englishContinuation:
            strategy=["连读首段末句和第二段首句，检查动作是否衔接。","复核人物、时态与原文矛盾的解决方式。"]
        }
        let now = EssayDate.stamp()
        // The shared wire schema requires integers. Offline checks never contribute to a score or baseline.
        let report = EssayReport(overallBand:"结构体检",subtotal:0,deduction:0,total:0,maxScore:maxScore,
            dimensions:[],issues:issues,strengths:[],strategy:strategy,
            summary:"\(count)\(kind.unit) · \(paragraphs.count) 段 · \(issues.count) 处待核对",
            warnings:["仅检查篇幅、分段与可定位的书写问题，立意和语言质量请用在线精批。"],
            count:count,targetCount:target,evaluationSource:"offline-quick",
            scoreLow:nil,scoreHigh:nil,personalBaseline:nil,suspectedTags:issues.compactMap(\.tagId))
        let titleSrc = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? clean : prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return EssayEntry(
            id: "ios-" + UUID().uuidString.prefix(12).lowercased(),
            kind: kind.rawValue, kindLabel: kind.shortTitle,
            title: String(titleSrc.prefix(30)),
            createdAt: now, prompt: prompt, text: clean,
            rubric: "离线结构与硬伤体检", report: report,
            model: "ios-local-check-v2", clientID: nil,
            updatedAtValue: now, primarySource: "offline-quick", consistency: nil, revisions: []
        )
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
}
