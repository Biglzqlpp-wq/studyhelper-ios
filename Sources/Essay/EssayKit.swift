import Foundation

struct EssayKit {
    let outline: String
    let words: [String]
    let samples: [String]
    let material: [String]
    let cues: [String]

    static func kit(_ kind: EssayKind) -> EssayKit {
        switch kind {
        case .chinese: return EssayKit(outline:"标题：〔用一句话表明判断〕\n\n材料中的矛盾是〔 〕。我的判断是〔 〕，因为〔 〕。\n\n先看〔分论点〕。〔人物与具体行动〕。这说明〔行动如何支持观点〕。\n\n如果〔反面条件〕，结论会怎样？关键在于〔适用边界〕。\n\n回到〔自己的真实选择〕，我会从〔行动〕做起。",
            words:["表面上", "追根究底", "倘若反过来", "这一判断的前提是", "同样面对", "选择不同，结果也随之改变", "问题的关键在于", "回到眼前的选择", "从这一点做起"],
            samples:["风能把船推得更快，掌舵的人却要先认清航向。", "与其用一句“贵在坚持”结束论证，不如追问，每一次坚持究竟修正了什么？", "当速度成了唯一的尺度，停下来核对方向就显得格外可贵。"],
            material:["《劝学》· 积土成山与积水成渊，适合论证积累为何能改变能力。补上一句量变通向质变的条件。", "《烛之武退秦师》· 从秦国的利害说起，说明说服要看见对方的处境。对照自己的表达方式。", "《拿来主义》· 对外来事物分类取舍，把“选择”落实为判断标准与行动。"],
            cues:["用自己的话回应材料的冲突，指出选择。", "补出一条从事实通向分论点的因果链。", "回扣首段的判断，写出一个可以做到的动作。"])
        case .englishApplication: return EssayKit(outline:"Dear [name],\n\nI am writing to [purpose].\n\n[Time and place]. [What we will do]. [Why it matters to the reader].\n\nCould you please [specific request] by [date]?\n\nYours,\nLi Hua",
            words:["I am writing to invite you to", "Thank you for taking the time to", "scheduled for", "in the school hall", "The highlight will be", "Would it be possible to", "Please let me know by Friday."],
            samples:["The workshop starts at three on Friday, giving us time to finish classes first.", "Could you let me know by Thursday so that I can reserve a seat for you?", "What I enjoyed most was the chance to work with students from other classes."],
            material:["教材中的校园生活话题 · 给出收信人需要的时间、地点和下一步。", "志愿活动话题 · 用一次具体分工说明自己能做什么，避免只写 enthusiastic。"],
            cues:["前两句交代收信人和写作目的。", "逐项核对题干要点，再补时间、地点或行动细节。", "礼貌提出可回答的请求，核对落款。"])
        case .englishContinuation: return EssayKit(outline:"[保留第一段给定首句] [动作承接上文]. [人物看到或听到的细节]. [选择及后果，给下一段首句铺垫].\n\n[保留第二段给定首句] [解决冲突的动作]. [人物反应]. [呼应原文意象].",
            words:["reached for", "glanced over her shoulder", "held out his hand", "knelt beside", "A wave of relief swept over", "Her heart sank.", "He let out a long breath.", "A moment later,", "Before I could reply,", "Only then did I realize"],
            samples:["She tightened her grip on the handle and took one careful step forward.", "The knot in his stomach finally loosened when he heard the familiar voice.", "Only then did I notice the muddy footprints leading back to the door."],
            material:["教材叙事中的人物变化 · 让迟疑、决定和行动顺次发生，读者能看出转折。", "人与自然话题 · 复用原文已有的物件或声音，让结尾呼应开头。"],
            cues:["保留段首句，核对时态、人称与原文线索。", "用人物的一个动作把本段接到下一段首句。", "通过动作或对话化解上文冲突，呼应原文细节。"])
        }
    }

    static func decode(_ raw: Data, kind: String, text: String) throws -> EssayEnvelope {
        // A fenced JSON response and a stringified report are both seen on older hosts.
        func object(_ data: Data) throws -> [String:Any] {
            if let map = try? JSONSerialization.jsonObject(with:data) as? [String:Any] { return map }
            let string = String(decoding:data,as:UTF8.self)
            guard let first = string.firstIndex(of:"{"), let last = string.lastIndex(of:"}"), first <= last,
                  let map = try JSONSerialization.jsonObject(with:Data(string[first...last].utf8)) as? [String:Any]
            else { throw EssayPayloadIssue.invalid }
            return map
        }
        var envelope = try object(raw)
        if var row = envelope["entry"] as? [String:Any] {
            if let value = row["report"] as? String { row["report"] = try object(Data(value.utf8)) }
            if var report = row["report"] as? [String:Any] {
                for key in ["total","subtotal","deduction","maxScore","count","targetCount"] {
                    if let s = report[key] as? String, let n = Int(s) { report[key] = n }
                }
                for key in ["strengths","warnings","strategy","issues"] where report[key] == nil { report[key] = [] }
                row["report"] = report
            }
            envelope["entry"] = row
        }
        let reply = try JSONDecoder().decode(EssayEnvelope.self,from:JSONSerialization.data(withJSONObject:envelope))
        if let entry = reply.entry {
            let score = entry.report
            let expected = kind == "chinese" ? [20,20,20] : (kind == "english_application" ? [5,5,5] : [5,10,10])
            guard !entry.id.isEmpty, entry.kind == kind, entry.text.trimmingCharacters(in:.whitespacesAndNewlines) == text,
                  score.maxScore == expected.reduce(0,+), (0...score.maxScore).contains(score.total),
                  score.dimensions.map(\.maxScore).sorted() == expected,
                  Set(score.dimensions.map(\.id)).count == 3,
                  score.dimensions.allSatisfy({ (0...$0.maxScore).contains($0.score) }) else { throw EssayPayloadIssue.invalid }
        }
        return reply
    }

    func paragraphs(_ entry: EssayEntry) -> [EssayParagraph] {
        let lines = entry.text.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
        let pairs = [("原因是因为","原因是"),("更加地更加","更加"),("I am agree","I agree"),
                     ("look forward to see ","look forward to seeing "),("discuss about ","discuss ")]
        return lines.enumerated().map { i,line in
            let match = entry.report.issues.first { !$0.quote.isEmpty && line.contains($0.quote) && !$0.title.contains("未检出") }
            let cue = cues[i == 0 ? 0 : (i == lines.count-1 ? 2 : 1)]
            if let pair = pairs.first(where: { line.contains($0.0) }) {
                return EssayParagraph(id:i,lead:String(line.prefix(40)),cue:cue,before:pair.0,after:pair.1)
            }
            return EssayParagraph(id:i,lead:String(line.prefix(40)),cue:match?.explanation ?? cue,
                                  before:match?.quote ?? "",after:entry.report.isOffline ? "" : (match?.upgraded ?? ""))
        }
    }

    static func comparison(_ entry: EssayEntry, _ revised: String) -> (before:Int, after:Int, edits:[String]) {
        let old = entry.text.components(separatedBy:.newlines).filter { !$0.isEmpty }
        let new = revised.components(separatedBy:.newlines).filter { !$0.isEmpty }
        var edits: [String] = []
        if old.count + new.count <= 800 {
            for change in new.difference(from:old) {
                switch change {
                case let .remove(i,x,_): edits.append("− \(i+1)　" + x)
                case let .insert(i,x,_): edits.append("+ \(i+1)　" + x)
                }
            }
        } else { edits = ["− " + entry.text,"+ " + revised] }
        func value(_ s: String) -> Int {
            LocalEssayEvaluator.evaluate(kind:entry.category,prompt:entry.prompt,text:s).report.issues.count
        }
        return (value(entry.text),value(revised),edits)
    }
}
enum EssayPayloadIssue: Error { case invalid }
struct EssayParagraph: Identifiable {
    let id: Int
    let lead, cue, before, after: String
}
