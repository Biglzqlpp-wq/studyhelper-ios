import SwiftUI
import Foundation

// MARK: - 确定性种子 PRNG（Mulberry32，与 Windows FocusLock 逐位一致）

struct WorksheetMulberry32 {
    private var state: UInt32

    init(seedString: String) {
        var h: UInt32 = 2166136261
        for u in (seedString.isEmpty ? "1" : seedString).utf16 {
            h ^= UInt32(u)
            h = h &* 16777619
        }
        self.state = h
    }

    mutating func nextDouble() -> Double {
        state = state &+ 0x6D2B79F5
        var t = (state ^ (state >> 15)) &* (1 | state)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        let out = t ^ (t >> 14)
        return Double(out) / 4294967296.0
    }

    mutating func shuffle<T>(_ input: [T]) -> [T] {
        var a = input
        guard a.count > 1 else { return a }
        for i in stride(from: a.count - 1, through: 1, by: -1) {
            let j = Int(floor(nextDouble() * Double(i + 1)))
            if i != j { a.swapAt(i, j) }
        }
        return a
    }
}

// MARK: - 数据模型与核心算法（精简释义 / 1:1 挖空 / 报题号 / 四类记忆法）

enum WorksheetBlankSide: String, Hashable {
    case en
    case cn
    var inverted: WorksheetBlankSide { self == .en ? .cn : .en }
}

struct WorksheetQuizItem: Identifiable, Hashable {
    let id: Int
    let no: Int
    let word: String
    let cn: String
    let blank: WorksheetBlankSide
}

struct WorksheetMemoryTip: Identifiable, Hashable {
    let id: Int
    let no: Int
    let word: String
    let cn: String
    let category: String
    let tip: String
}

enum VocabWorksheetEngine {
    static func makeNewSeed() -> String {
        let f = DateFormatter()
        f.dateFormat = "MMdd"
        let prefix = f.string(from: Date())
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<4).map { _ in chars.randomElement() ?? "A" })
        return "\(prefix)-\(suffix)"
    }

    static func compactCn(_ raw: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 16 { return trimmed }
        let parts = trimmed
            .components(separatedBy: CharacterSet(charactersIn: "；;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var out = ""
        for p in parts {
            let next = out.isEmpty ? p : "\(out)；\(p)"
            if next.count > 16 && !out.isEmpty { break }
            out = next
        }
        if out.count > 18 {
            return String(out.prefix(17)) + "…"
        }
        return out
    }

    static func buildQuizItems(
        pool: [(String, String)],
        count: Int,
        seed: String,
        forcedBlankMap: [String: WorksheetBlankSide] = [:]
    ) -> [WorksheetQuizItem] {
        var rng = WorksheetMulberry32(seedString: seed)
        var cleaned: [(String, String)] = []
        var seen: Set<String> = []
        for (rawW, rawCn) in pool {
            let w = rawW.trimmingCharacters(in: .whitespacesAndNewlines)
            let cn = compactCn(rawCn)
            guard !w.isEmpty, !cn.isEmpty else { continue }
            let key = w.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            cleaned.append((w, cn))
        }
        var picked = rng.shuffle(cleaned)
        if count > 0 && picked.count > count {
            picked = Array(picked.prefix(count))
        }
        let n = picked.count
        let half = (n + 1) / 2
        var blanks: [WorksheetBlankSide] = (0..<n).map { $0 < half ? .en : .cn }
        blanks = rng.shuffle(blanks)
        return picked.enumerated().map { idx, pair in
            let key = pair.0.lowercased()
            let side = forcedBlankMap[key] ?? blanks[idx]
            return WorksheetQuizItem(id: idx + 1, no: idx + 1, word: pair.0, cn: pair.1, blank: side)
        }
    }

    @MainActor static func parseQuestionNos(_ input:String,maxNo:Int) -> [Int] {
        VocabReview.parse(input,count:maxNo).nos
    }

    private static let confusableMap: [String: String] = [
        "adapt": "adopt(收养/采纳) vs adapt(适应：a+apt适合)",
        "adopt": "adopt(收养/采纳：opt选择) vs adapt(适应)",
        "affect": "affect(v.影响) vs effect(n.效果)",
        "acquire": "acquire(获得) vs inquire(询问) vs require(要求)",
        "inquire": "inquire(询问) vs acquire(获得) vs require(要求)",
        "assess": "assess(评估) vs access(通道/进入)",
        "access": "access(通道/进入) vs assess(评估)",
        "arise": "arise(出现/产生) vs arouse(唤起) vs rise(上升)",
        "barrier": "barrier(障碍：bar栅栏) vs carrier(载体)",
        "confirm": "confirm(确认：firm坚定) vs conform(遵守)",
        "content": "content(满足的/内容) vs context(语境) vs contest(竞赛)",
        "differ": "differ(不同) vs defer(推迟) vs offer(提供)",
        "distinguish": "distinguish(区分) vs extinguish(熄灭)",
        "embarrassed": "embarrassed(尴尬的：双r双s，bar栏杆拦住窘迫)",
        "employ": "employ(雇用/采用) vs deploy(部署)",
        "incident": "incident(事件) vs accident(意外事故)",
        "interpret": "interpret(解释/口译) vs interrupt(打断)",
        "occupy": "occupy(占据) vs occur(发生)",
        "perceive": "perceive(察觉：per贯穿+ceive拿) vs receive(收到)",
        "preserve": "preserve(保护) vs reserve(预订/保留) vs observe(观察)",
        "reliable": "reliable(可靠的：rely+able) vs liable(易……的)",
        "reveal": "reveal(揭露：re反向+veal面纱) vs review(复习)",
        "witness": "witness(目击/证人：wit知晓+ness)"
    ]

    private static let affixRules: [(String, String)] = [
        ("^(un|in|im|dis|non)", "否定前缀（不/非/相反）"),
        ("^re", "前缀 re-（再/重新/回）"),
        ("^(pre|fore)", "前缀 pre-/fore-（在……之前）"),
        ("^inter", "前缀 inter-（在……之间/互相）"),
        ("^trans", "前缀 trans-（跨过/转换）"),
        ("^sub", "前缀 sub-（在下面/次级）"),
        ("^over", "前缀 over-（过度/在上方）"),
        ("^(com|con|col)", "前缀 com-/con-（共同/加强）"),
        ("(tion|sion)$", "名词后缀 -tion/-sion（行为/结果）"),
        ("ment$", "名词后缀 -ment（状态/结果）"),
        ("(able|ible)$", "形容词后缀 -able/-ible（可……的）"),
        ("(ful|less)$", "形容词后缀 -ful（充满）/-less（无）"),
        ("(ize|ise|fy)$", "动词后缀（使……化）"),
        ("ly$", "副词后缀 -ly（……地）"),
        ("(al|ic|ive|ous)$", "形容词后缀（具有……性质的）")
    ]

    static func classifyMemory(_ item: WorksheetQuizItem) -> WorksheetMemoryTip {
        let w = item.word.lowercased()
        if let hint = confusableMap[w] {
            return WorksheetMemoryTip(id: item.no, no: item.no, word: item.word, cn: item.cn, category: "形近对比", tip: hint)
        }
        if w.contains(" ") {
            return WorksheetMemoryTip(
                id: item.no, no: item.no, word: item.word, cn: item.cn,
                category: "熟词变形",
                tip: "短语拆解：抓核心动词/介词逻辑（「\(item.word)」→ \(item.cn)），造一个 6 词短句绑定场景"
            )
        }
        var hits: [String] = []
        for (pat, desc) in affixRules {
            if w.range(of: pat, options: .regularExpression) != nil {
                hits.append(desc)
            }
        }
        if hits.count >= 2 || (hits.count == 1 && w.count >= 7) {
            return WorksheetMemoryTip(
                id: item.no, no: item.no, word: item.word, cn: item.cn,
                category: "词根词缀",
                tip: hits.prefix(2).joined(separator: " + ") + " → 结合释义「\(item.cn)」拆解拼写"
            )
        }
        if w.range(of: "(ed|ing|er|or|ist|ness|ity)$", options: .regularExpression) != nil {
            return WorksheetMemoryTip(
                id: item.no, no: item.no, word: item.word, cn: item.cn,
                category: "熟词变形",
                tip: "由熟词词干加词尾变形而来，先锁定词干再记「\(item.cn)」"
            )
        }
        return WorksheetMemoryTip(
            id: item.no, no: item.no, word: item.word, cn: item.cn,
            category: "画面谐音",
            tip: "把「\(item.word)」的读音与「\(item.cn)」绑成一个夸张 3 秒画面，并朗读 2 遍强化听觉回路"
        )
    }
}

// MARK: - 纯 Swift Stored ZIP + OOXML 严格单页 A4 .docx 生成器

enum PureSwiftDocxBuilder {
    private static let crcTable: [UInt32] = {
        (0..<256).map { n -> UInt32 in
            var c = UInt32(n)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for byte in data {
            c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFFFFFF
    }

    private static func appendLE16(_ buf: inout Data, _ v: UInt16) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { buf.append(contentsOf: $0) }
    }

    private static func appendLE32(_ buf: inout Data, _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { buf.append(contentsOf: $0) }
    }

    private static func buildZip(_ entries: [(String, Data)]) -> Data {
        var body = Data()
        var central = Data()
        for (name, data) in entries {
            let nameData = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(body.count)

            var lh = Data()
            appendLE32(&lh, 0x04034B50)
            appendLE16(&lh, 20)
            appendLE16(&lh, 0)
            appendLE16(&lh, 0) // stored
            appendLE16(&lh, 0)
            appendLE16(&lh, 0)
            appendLE32(&lh, crc)
            appendLE32(&lh, UInt32(data.count))
            appendLE32(&lh, UInt32(data.count))
            appendLE16(&lh, UInt16(nameData.count))
            appendLE16(&lh, 0)
            lh.append(nameData)
            body.append(lh)
            body.append(data)

            var ch = Data()
            appendLE32(&ch, 0x02014B50)
            appendLE16(&ch, 20)
            appendLE16(&ch, 20)
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE32(&ch, crc)
            appendLE32(&ch, UInt32(data.count))
            appendLE32(&ch, UInt32(data.count))
            appendLE16(&ch, UInt16(nameData.count))
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE16(&ch, 0)
            appendLE32(&ch, 0)
            appendLE32(&ch, offset)
            ch.append(nameData)
            central.append(ch)
        }
        var eocd = Data()
        appendLE32(&eocd, 0x06054B50)
        appendLE16(&eocd, 0)
        appendLE16(&eocd, 0)
        appendLE16(&eocd, UInt16(entries.count))
        appendLE16(&eocd, UInt16(entries.count))
        appendLE32(&eocd, UInt32(central.count))
        appendLE32(&eocd, UInt32(body.count))
        appendLE16(&eocd, 0)

        var out = Data()
        out.append(body)
        out.append(central)
        out.append(eocd)
        return out
    }

    private static func xmlEsc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func buildDocxData(
        title: String,
        seed: String,
        modeLabel: String,
        items: [WorksheetQuizItem],
        isAnswer: Bool
    ) -> Data {
        let total = items.count
        let rowsPerCol = max(1, (total + 1) / 2)
        let rowTwips = min(540, max(360, 13600 / rowsPerCol))
        let fontHalfPt = rowsPerCol > 26 ? 17 : (rowsPerCol > 20 ? 18 : 20)
        let colWidths = [620, 1850, 2720, 400, 620, 1850, 2720]

        func cellXml(
            _ text: String,
            width: Int,
            align: String = "left",
            bold: Bool = false,
            color: String? = nil,
            fill: String? = nil,
            sz: Int? = nil,
            spacer: Bool = false
        ) -> String {
            let bTag = bold ? "<w:b/>" : ""
            let cTag = color.map { "<w:color w:val=\"\($0)\"/>" } ?? ""
            let fTag = fill.map { "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\($0)\"/>" } ?? ""
            let sVal = sz ?? fontHalfPt
            let borders = spacer
                ? "<w:tcBorders><w:top w:val=\"none\"/><w:bottom w:val=\"none\"/><w:left w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/><w:right w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/></w:tcBorders>"
                : "<w:tcBorders><w:top w:val=\"single\" w:sz=\"4\" w:color=\"94A3B8\"/><w:bottom w:val=\"single\" w:sz=\"4\" w:color=\"94A3B8\"/><w:left w:val=\"single\" w:sz=\"4\" w:color=\"94A3B8\"/><w:right w:val=\"single\" w:sz=\"4\" w:color=\"94A3B8\"/></w:tcBorders>"
            return "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/>\(borders)\(fTag)<w:vAlign w:val=\"center\"/><w:tcMar><w:top w:w=\"15\" w:type=\"dxa\"/><w:bottom w:w=\"15\" w:type=\"dxa\"/><w:left w:w=\"55\" w:type=\"dxa\"/><w:right w:w=\"55\" w:type=\"dxa\"/></w:tcMar></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"220\" w:lineRule=\"auto\"/><w:jc w:val=\"\(align)\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"宋体\" w:cs=\"Times New Roman\"/>\(bTag)\(cTag)<w:sz w:val=\"\(sVal)\"/><w:szCs w:val=\"\(sVal)\"/></w:rPr><w:t xml:space=\"preserve\">\(xmlEsc(text))</w:t></w:r></w:p></w:tc>"
        }

        let gridXml = "<w:tblGrid>" + colWidths.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined() + "</w:tblGrid>"
        let headerRow = "<w:tr><w:trPr><w:trHeight w:val=\"400\" w:hRule=\"exact\"/><w:tblHeader/></w:trPr>"
            + cellXml("序号", width: colWidths[0], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + cellXml("英文单词 / 短语", width: colWidths[1], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + cellXml("词性及中文释义", width: colWidths[2], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + cellXml("", width: colWidths[3], spacer: true)
            + cellXml("序号", width: colWidths[4], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + cellXml("英文单词 / 短语", width: colWidths[5], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + cellXml("词性及中文释义", width: colWidths[6], align: "center", bold: true, color: "14233C", fill: "E8EEF5", sz: 18)
            + "</w:tr>"

        func sideCells(_ it: WorksheetQuizItem?, _ c0: Int, _ c1: Int, _ c2: Int) -> String {
            guard let it else {
                return cellXml("", width: c0) + cellXml("", width: c1) + cellXml("", width: c2)
            }
            let showEn = isAnswer || it.blank != .en
            let showCn = isAnswer || it.blank != .cn
            let hiEn = isAnswer && it.blank == .en
            let hiCn = isAnswer && it.blank == .cn
            return cellXml("\(it.no)", width: c0, align: "center")
                + cellXml(showEn ? it.word : "", width: c1, bold: hiEn, color: hiEn ? "C00000" : nil, fill: hiEn ? "FFF4CC" : nil)
                + cellXml(showCn ? it.cn : "", width: c2, bold: hiCn, color: hiCn ? "0B5394" : nil, fill: hiCn ? "FFF4CC" : nil)
        }

        var bodyRows = ""
        for r in 0..<rowsPerCol {
            let leftItem = r < items.count ? items[r] : nil
            let rightItem = (r + rowsPerCol) < items.count ? items[r + rowsPerCol] : nil
            bodyRows += "<w:tr><w:trPr><w:trHeight w:val=\"\(rowTwips)\" w:hRule=\"exact\"/></w:trPr>"
                + sideCells(leftItem, colWidths[0], colWidths[1], colWidths[2])
                + cellXml("", width: colWidths[3], spacer: true)
                + sideCells(rightItem, colWidths[4], colWidths[5], colWidths[6])
                + "</w:tr>"
        }

        let fullTitle = title + (isAnswer ? "（对照答案）" : " 单词检测单")
        let infoLine = isAnswer
            ? "随机种子：\(seed)    模式：\(modeLabel)    共 \(total) 题（黄底高亮为挖空答案）"
            : "班级：____________    姓名：____________    日期：____________    得分：______ / \(total)    [Seed: \(seed)]"
        let reqLine = "【要求】中英互译随机抽测（共 \(total) 题，每题 1 分）：给出中文及词性请拼写英文单词或短语；给出英文请写出中文释义。"

        let docXml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>"
            + "<w:p><w:pPr><w:jc w:val=\"center\"/><w:spacing w:before=\"0\" w:after=\"60\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"黑体\" w:cs=\"Times New Roman\"/><w:b/><w:color w:val=\"14233C\"/><w:sz w:val=\"27\"/><w:szCs w:val=\"27\"/></w:rPr><w:t>\(xmlEsc(fullTitle))</w:t></w:r></w:p>"
            + "<w:p><w:pPr><w:jc w:val=\"center\"/><w:spacing w:before=\"0\" w:after=\"40\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"宋体\" w:cs=\"Times New Roman\"/><w:color w:val=\"282828\"/><w:sz w:val=\"19\"/><w:szCs w:val=\"19\"/></w:rPr><w:t xml:space=\"preserve\">\(xmlEsc(infoLine))</w:t></w:r></w:p>"
            + "<w:p><w:pPr><w:jc w:val=\"center\"/><w:spacing w:before=\"0\" w:after=\"80\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"宋体\" w:cs=\"Times New Roman\"/><w:color w:val=\"5A5F69\"/><w:sz w:val=\"17\"/><w:szCs w:val=\"17\"/></w:rPr><w:t>\(xmlEsc(reqLine))</w:t></w:r></w:p>"
            + "<w:tbl><w:tblPr><w:tblW w:w=\"10780\" w:type=\"dxa\"/><w:jc w:val=\"center\"/><w:tblLayout w:type=\"fixed\"/><w:tblBorders><w:top w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/><w:bottom w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/><w:left w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/><w:right w:val=\"single\" w:sz=\"8\" w:color=\"2C3E50\"/></w:tblBorders></w:tblPr>\(gridXml)\(headerRow)\(bodyRows)</w:tbl>"
            + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"540\" w:right=\"563\" w:bottom=\"500\" w:left=\"563\" w:header=\"200\" w:footer=\"200\"/></w:sectPr>"
            + "</w:body></w:document>"

        let contentTypes = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"
        let rels = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"

        return buildZip([
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rels.utf8)),
            ("word/document.xml", Data(docXml.utf8))
        ])
    }

    static func writeTempDocx(
        filename: String,
        title: String,
        seed: String,
        modeLabel: String,
        items: [WorksheetQuizItem],
        isAnswer: Bool
    ) -> URL? {
        let safe = filename.replacingOccurrences(of: "[\\\\/:*?\"<>|]+", with: "_", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        let data = buildDocxData(title: title, seed: seed, modeLabel: modeLabel, items: items, isAnswer: isAnswer)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - iOS 单页 A4 单词检测单 & 二刷闭环视图

struct VocabWorksheetView: View {
    @EnvironmentObject private var store:LocalStore
    @State private var owner=""
    @State private var originalTitle=""
    @State private var priorWords:[VocabReviewWord]=[]
    @State private var reviewMessage=""
    @State private var invalidNumbers=false
    @State private var scheduledDay=""
    @State private var scheduledTime=""
    private var selectedWords:[VocabReviewWord] {
        items.filter { wrongNos.contains($0.no) }.map {
            VocabReviewWord(no:$0.no,word:$0.word.trimmingCharacters(in:.whitespacesAndNewlines),
                            cn:$0.cn.trimmingCharacters(in:.whitespacesAndNewlines),blank:$0.blank.rawValue)
        }
    }
    private func refreshClock() {
        guard let day=Calendar.current.date(byAdding:.day,value:1,to:Date()) else{return}
        scheduledDay=TaskDate.dayKey(for:day)
        scheduledTime=(try? VocabReview.time(store,day:scheduledDay)) ?? ""
    }
    private var scheduleButton:some View {
        let picked=wrongNos.isEmpty ? priorWords : selectedWords
        let count=picked.count
        let fromOriginal=wrongNos.isEmpty && !priorWords.isEmpty
        return VStack(alignment:.leading,spacing:DS.Spacing.tight) {
            if invalidNumbers { Text("请核对题号，范围是 1 到 \(items.count)。").font(.caption).foregroundStyle(DS.Palette.accent) }
            Button {
                guard owner==store.spaceID else {reviewMessage="账号已切换，请重新生成检测单。";return}
                do {reviewMessage=try VocabReview.schedule(store,owner:owner,title:originalTitle,words:picked)}
                catch {reviewMessage=error.localizedDescription}
                refreshClock()
            } label: {
                Text((fromOriginal ? "原卷 " : "")+String(count)+" 词入错题本 · 明早 "+scheduledTime+" 二刷 10 分钟")
            }
            .buttonStyle(LSButtonStyle(kind:.ghost))
            .disabled(invalidNumbers || count==0 || owner != store.spaceID)
            if !reviewMessage.isEmpty {Text(reviewMessage).font(.caption).foregroundStyle(DS.Palette.brass)}
            else if scheduledTime.isEmpty && count>0 {Text("明早没有连续的 10 分钟，请核对作息。").font(.caption)}
        }
    }

    let editionName: String
    let volume: TextbookVolume
    let unit: TextbookUnit

    @State private var scopeBook: Bool = false
    @State private var questionCount: Int = 60
    @State private var seedText: String = VocabWorksheetEngine.makeNewSeed()
    @State private var modeLabel: String = "整单元首刷"
    @State private var items: [WorksheetQuizItem] = []
    @State private var wrongNos: Set<Int> = []
    @State private var wrongInput: String = ""
    @State private var mixOldWords: Bool = true
    @State private var quizFileURL: URL? = nil
    @State private var ansFileURL: URL? = nil
    @State private var statusMsg: String = "点击「生成检测单」立即生成严格 1 页 A4 双栏 .docx 与同种子对照答案。"

    private var sheetTitle: String {
        scopeBook ? "\(editionName)\(volume.name) 整册汇总" : "\(editionName)\(volume.name) \(unit.name)"
    }

    private var currentPool: [(String, String)] {
        if scopeBook {
            return volume.units.flatMap { $0.pairs }
        }
        return unit.pairs
    }

    private var memoryTips: [WorksheetMemoryTip] {
        wrongNos.sorted().compactMap { no in
            guard no >= 1 && no <= items.count else { return nil }
            return VocabWorksheetEngine.classifyMemory(items[no - 1])
        }
    }

    var body: some View {
        LSPage(
            no: "15C",
            en: "A4 WORKSHEET",
            title: "单页 A4 检测单 (.docx)",
            subtitle: "1:1 中英混合挖空 · 严格单页双栏排版 · 同种子高亮答案 · 报题号四类记忆法 · 反转挖空二刷",
            sideTop: "SEED",
            sideBottom: seedText
        ) {
            configCard
            if !items.isEmpty {
                exportCard
                previewCard
                wrongAndMemoryCard
            }
        }
        .onAppear {
            if items.isEmpty { generateWhole(newSeed: false) }
            refreshClock()
        }
        .onChange(of:store.spaceID) { _,_ in
            priorWords=[];items=[];wrongNos=[];wrongInput=""
            quizFileURL=nil;ansFileURL=nil;reviewMessage="";statusMsg="账号已切换，请重新生成检测单。"
        }
        .onChange(of:wrongInput) { _,input in
            let parsed=VocabReview.parse(input,count:items.count)
            invalidNumbers=parsed.invalid
            wrongNos=Set(parsed.nos)
            reviewMessage=""
        }
        .onChange(of:store.dataVersion) { _,_ in refreshClock() }
    }

    private var configCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text("1. 抽题范围与确定性种子")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)

                Picker("范围", selection: $scopeBook) {
                    Text("当前单元").tag(false)
                    Text("整册汇总(支持60题)").tag(true)
                }
                .pickerStyle(.segmented)

                HStack(spacing: DS.Spacing.tight) {
                    Text("题量").font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.text3)
                    ForEach([15, 30, 40, 50, 60], id: \.self) { cnt in
                        let on = questionCount == cnt
                        Button("\(cnt)") { questionCount = cnt }
                            .font(.system(size: 12, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? .white : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.xs)
                            .background(on ? DS.Palette.accent : DS.Palette.card3)
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    Text("Seed").font(.caption.monospaced()).foregroundStyle(DS.Palette.text3)
                    TextField("随机种子", text: $seedText)
                        .font(DS.Typography.caption.monospaced())
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        DSHaptics.tap()
                        generateWhole(newSeed: false)
                    } label: {
                        Text("生成检测单").font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(.white)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)

                    Button {
                        DSHaptics.tap()
                        generateWhole(newSeed: true)
                    } label: {
                        Text("换种子重抽").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(DS.Palette.text1)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }

                Text(statusMsg)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.brass)
            }
        }
    }

    private var exportCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text("2. 导出单页 A4 Word（可直接打印 / 发微信 / WPS）")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)

                HStack(spacing: DS.Spacing.sm) {
                    if let qURL = quizFileURL {
                        ShareLink(item: qURL) {
                            Label("导出检测单 .docx", systemImage: "doc.text.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(.white)
                                .background(DS.Palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                    }
                    if let aURL = ansFileURL {
                        ShareLink(item: aURL) {
                            Label("同种子答案 .docx", systemImage: "checkmark.seal.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(Color.black)
                                .background(DS.Palette.brass)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                    }
                }
            }
        }
    }

    private var previewCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text("3. 题目预览（轻点题号标错题）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("\(items.count) 题 · \(modeLabel)")
                        .font(.caption2)
                        .foregroundStyle(DS.Palette.text3)
                }

                ForEach(items) { it in
                    let isBad = wrongNos.contains(it.no)
                    Button {
                        if isBad { wrongNos.remove(it.no) } else { wrongNos.insert(it.no) }
                        wrongInput = wrongNos.sorted().map(String.init).joined(separator: " ")
                    } label: {
                        HStack(spacing: DS.Spacing.sm) {
                            Text("#\(it.no)")
                                .font(DS.Typography.small.monospaced().weight(.bold))
                                .frame(width: 34, alignment: .center)
                                .foregroundStyle(isBad ? .white : DS.Palette.brass)
                                .padding(.vertical, DS.Spacing.xxs)
                                .background(isBad ? Color.red.opacity(0.8) : DS.Palette.card3)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                            Text(it.blank == .en ? "________" : it.word)
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(it.blank == .en ? DS.Palette.text3 : DS.Palette.text1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(it.blank == .cn ? "________" : it.cn)
                                .font(DS.Typography.small)
                                .foregroundStyle(it.blank == .cn ? DS.Palette.text3 : DS.Palette.text2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, DS.Spacing.xs)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var wrongAndMemoryCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text("4. 报题号 → 四类记忆法 → 错词反挖空二刷")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)

                HStack(spacing: DS.Spacing.sm) {
                    TextField("如：3 7 12 15-18", text: $wrongInput)
                        .font(DS.Typography.caption)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    Button("解析题号") {
                        let parsed = VocabWorksheetEngine.parseQuestionNos(wrongInput, maxNo: items.count)
                        wrongNos = Set(parsed)
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.sm)
                    .background(DS.Palette.card3)
                    .foregroundStyle(DS.Palette.text1)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }

                scheduleButton
                Toggle("错词二刷时混入约 35% 旧词防猜题", isOn: $mixOldWords)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.text2)

                Button {
                    DSHaptics.tap()
                    generateWrongReinforce()
                } label: {
                    Text("生成错词定向反挖空二刷单（已选 \(wrongNos.count) 题）")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(.white)
                        .background(wrongNos.isEmpty ? Color.gray.opacity(0.45) : DS.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .disabled(wrongNos.isEmpty)
                .buttonStyle(.plain)

                if !memoryTips.isEmpty {
                    let cats = ["熟词变形", "词根词缀", "形近对比", "画面谐音"]
                    ForEach(cats, id: \.self) { cat in
                        let list = memoryTips.filter { $0.category == cat }
                        if !list.isEmpty {
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("【\(cat)】(\(list.count))")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(DS.Palette.brass)
                                ForEach(list) { t in
                                    Text("#\(t.no) \(t.word)（\(t.cn)）— \(t.tip)")
                                        .font(.caption)
                                        .foregroundStyle(DS.Palette.text2)
                                }
                            }
                            .padding(DS.Spacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                    }
                }
            }
        }
    }

    private func generateWhole(newSeed: Bool) {
        owner=store.spaceID;originalTitle=sheetTitle;priorWords=[];invalidNumbers=false;reviewMessage=""
        let s = newSeed ? VocabWorksheetEngine.makeNewSeed() : (seedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? VocabWorksheetEngine.makeNewSeed() : seedText.trimmingCharacters(in: .whitespacesAndNewlines))
        seedText = s
        modeLabel = newSeed ? "整单元重新洗牌" : "整单元首刷"
        items = VocabWorksheetEngine.buildQuizItems(pool: currentPool, count: questionCount, seed: s)
        wrongNos = []
        wrongInput = ""
        refreshDocxExports()
        statusMsg = "✓ 已生成 \(items.count) 题（1:1 中英混合挖空，Seed=\(s)）"
    }

    private func generateWrongReinforce() {
        let pickedWrong = wrongNos.sorted().compactMap { no in
            (no >= 1 && no <= items.count) ? items[no - 1] : nil
        }
        guard !pickedWrong.isEmpty else { return }
        priorWords=selectedWords
        var forced: [String: WorksheetBlankSide] = [:]
        var pool: [(String, String)] = []
        for it in pickedWrong {
            forced[it.word.lowercased()] = it.blank.inverted
            pool.append((it.word, it.cn))
        }
        if mixOldWords {
            let others = items.filter { !wrongNos.contains($0.no) }
            let mixCount = max(2, min(others.count, Int(ceil(Double(pickedWrong.count) * 0.35))))
            var rng = WorksheetMulberry32(seedString: seedText + "-mix")
            for it in rng.shuffle(others).prefix(mixCount) {
                pool.append((it.word, it.cn))
            }
        }
        let s = VocabWorksheetEngine.makeNewSeed()
        seedText = s
        modeLabel = "错词定向二刷（反转挖空）"
        items = VocabWorksheetEngine.buildQuizItems(pool: pool, count: pool.count, seed: s, forcedBlankMap: forced)
        wrongNos = []
        wrongInput = ""
        refreshDocxExports()
        statusMsg = "✓ 已生成错词定向反挖空二刷单（\(items.count) 题，Seed=\(s)）"
    }

    private func refreshDocxExports() {
        guard !items.isEmpty else { return }
        quizFileURL = PureSwiftDocxBuilder.writeTempDocx(
            filename: "\(sheetTitle)_检测单_\(seedText).docx",
            title: sheetTitle, seed: seedText, modeLabel: modeLabel, items: items, isAnswer: false
        )
        ansFileURL = PureSwiftDocxBuilder.writeTempDocx(
            filename: "\(sheetTitle)_对照答案_\(seedText).docx",
            title: sheetTitle, seed: seedText, modeLabel: modeLabel, items: items, isAnswer: true
        )
    }
}
