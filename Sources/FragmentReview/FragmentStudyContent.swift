import Foundation

// MARK: - 碎片复习 · 内容库
//
// 只做 iOS 端能力，不新增服务端接口：
// - 英语单词复用 Resources/Vocab 与 VocabLibrary.curated；
// - 英语短语用一份随包高频搭配表，保证离线可用；
// - 古诗文复用 ReciteLibrary 与 VerseSplitter；
// - 政史地核心大题要点随包内置，断网也能刷。
// 三种模式：看中文想英文 / 挖空默写 / 语音朗读。

enum FragmentStudyKind: String, CaseIterable, Identifiable {
    case englishWord = "英语单词"
    case englishPhrase = "英语短语"
    case chineseVerse = "古诗文"
    case politics = "政治"
    case history = "历史"
    case geography = "地理"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .englishWord: return "textformat.abc"
        case .englishPhrase: return "quote.bubble"
        case .chineseVerse: return "text.book.closed"
        case .politics: return "person.3"
        case .history: return "clock.arrow.circlepath"
        case .geography: return "globe.asia.australia"
        }
    }

    var language: String {
        switch self {
        case .englishWord, .englishPhrase: return "en-US"
        default: return "zh-CN"
        }
    }

    /// 朗读文体：单词走 word，其余走 passage，服务端会按文体选择语速与切分。
    var voiceStyle: VoiceStyle {
        switch self {
        case .englishWord: return .word
        case .englishPhrase: return .sentence
        default: return .passage
        }
    }
}

struct FragmentStudyItem: Identifiable, Hashable {
    let id: String
    let kind: FragmentStudyKind
    /// 看中文想英文 / 情景默写时的提示面。
    let prompt: String
    let answer: String
    let hint: String
    /// 挖空默写用的题干；没有独立题干时退回 prompt。
    let gapPrompt: String
    let audioText: String
    let note: String

    var language: String { kind.language }
    var style: VoiceStyle { kind.voiceStyle }
}

enum FragmentStudyBuilder {
    static func all() -> [FragmentStudyItem] {
        englishWords() + englishPhrases() + chineseVerse() + corePoints()
    }

    // MARK: - 英语

    private static func englishWords() -> [FragmentStudyItem] {
        VocabLibrary.curated.map { word in
            let meaning = word.pos.isEmpty ? word.cn : "\(word.pos) \(word.cn)"
            let example = word.examples.first ?? ""
            let gap = example.isEmpty
                ? "\(word.word.prefix(1))____（\(word.cn)）"
                : example.replacingOccurrences(of: word.word, with: "____", options: .caseInsensitive)
            return FragmentStudyItem(
                id: "word:\(word.id)",
                kind: .englishWord,
                prompt: meaning,
                answer: word.word,
                hint: word.phonetic.isEmpty ? "看释义回忆拼写" : word.phonetic,
                gapPrompt: gap,
                audioText: word.word,
                note: example
            )
        }
    }

    private static let phrases: [(String, String)] = [
        ("account for", "解释；占比"),
        ("adapt to", "适应"),
        ("be aware of", "意识到"),
        ("be responsible for", "对……负责"),
        ("break down", "出故障；分解"),
        ("bring about", "带来；引起"),
        ("carry out", "执行；开展"),
        ("come up with", "想出"),
        ("deal with", "处理；应对"),
        ("depend on", "依靠；取决于"),
        ("figure out", "弄明白"),
        ("focus on", "专注于"),
        ("get rid of", "摆脱；去除"),
        ("give up", "放弃"),
        ("look forward to", "期待"),
        ("make up for", "弥补"),
        ("pay attention to", "注意"),
        ("put off", "推迟"),
        ("rely on", "依赖"),
        ("set up", "建立；设置"),
        ("take part in", "参加"),
        ("turn out", "结果是；证明是"),
        ("work out", "解决；锻炼"),
        ("in charge of", "负责")
    ]

    private static func englishPhrases() -> [FragmentStudyItem] {
        phrases.enumerated().map { index, pair in
            let split = pair.0.split(separator: " ")
            let masked = split.enumerated().map { itemIndex, piece in
                itemIndex == min(1, split.count - 1) ? "____" : String(piece)
            }.joined(separator: " ")
            return FragmentStudyItem(
                id: "phrase:\(index)",
                kind: .englishPhrase,
                prompt: pair.1,
                answer: pair.0,
                hint: "动词 / 介词搭配",
                gapPrompt: "\(masked)（\(pair.1)）",
                audioText: pair.0,
                note: pair.1
            )
        }
    }

    // MARK: - 古诗文

    private static func chineseVerse() -> [FragmentStudyItem] {
        var items: [FragmentStudyItem] = []
        for passage in ReciteLibrary.passages {
            for line in VerseSplitter.lines(for: passage) {
                items.append(FragmentStudyItem(
                    id: "verse:\(line.id)",
                    kind: .chineseVerse,
                    prompt: line.previous.map { "上句：\($0)" } ?? "《\(passage.title)》开篇",
                    answer: line.text,
                    hint: firstCharacters(line.text),
                    gapPrompt: blanked(line.text),
                    audioText: line.text,
                    note: passage.subtitle
                ))
            }
            for question in passage.questions.prefix(2) {
                items.append(FragmentStudyItem(
                    id: "verseq:\(question.id)",
                    kind: .chineseVerse,
                    prompt: question.prompt,
                    answer: question.answer,
                    hint: question.hint.isEmpty ? "先想上下句" : question.hint,
                    gapPrompt: question.prompt,
                    audioText: question.answer,
                    note: "《\(passage.title)》情景默写"
                ))
            }
        }
        return items
    }

    private static func firstCharacters(_ text: String) -> String {
        let clauses = text.components(separatedBy: CharacterSet(charactersIn: "，。；！？、"))
            .filter { !$0.isEmpty }
        return clauses.compactMap { $0.first }.map(String.init).joined(separator: " / ")
    }

    /// 保留首尾各两字，其余遮成下划线，保证还能靠上下文回忆。
    private static func blanked(_ text: String) -> String {
        let characters = Array(text)
        guard characters.count > 6 else { return text }
        let head = String(characters.prefix(2))
        let tail = String(characters.suffix(2))
        let blanks = String(repeating: "＿", count: max(2, characters.count - 4))
        return head + blanks + tail
    }

    // MARK: - 政史地核心大题

    private struct CorePoint {
        let kind: FragmentStudyKind
        let prompt: String
        let answer: String
        let hint: String
    }

    private static let corePointsSeed: [CorePoint] = [
        // 政治
        CorePoint(kind: .politics,
                  prompt: "全过程人民民主的特点和优势是什么？",
                  answer: "① 党的领导、人民当家作主、依法治国有机统一。\n② 全链条、全方位、全覆盖，贯穿民主选举、协商、决策、管理、监督。\n③ 最广泛、最真实、最管用。\n④ 有事好商量，众人的事情由众人商量。",
                  hint: "答题角度：本质 + 全链条 + 三个最 + 协商"),
        CorePoint(kind: .politics,
                  prompt: "如何建设法治政府？",
                  answer: "① 职能科学、权责法定。\n② 依法行政，规范公正文明执法。\n③ 政务公开，自觉接受监督。\n④ 优化公共服务，提高行政效能。",
                  hint: "答题角度：职能 / 执法 / 公开 / 服务"),
        CorePoint(kind: .politics,
                  prompt: "新发展理念的内涵及各自地位。",
                  answer: "创新、协调、绿色、开放、共享。\n创新是第一动力；协调是内在要求；绿色是必要条件；开放是必由之路；共享是本质要求。",
                  hint: "答题角度：五大理念 + 各自定位"),
        CorePoint(kind: .politics,
                  prompt: "文化自信的来源有哪些？",
                  answer: "① 中华优秀传统文化。\n② 革命文化。\n③ 社会主义先进文化。\n④ 中国特色社会主义伟大实践。",
                  hint: "答题角度：传统文化 / 革命文化 / 先进文化 / 实践"),
        CorePoint(kind: .politics,
                  prompt: "人民代表大会制度的优势是什么？",
                  answer: "① 坚持中国共产党领导。\n② 保证人民当家作主。\n③ 实行民主集中制。\n④ 保证国家机关协调高效运转。",
                  hint: "答题角度：党的领导 / 人民当家作主 / 民主集中制 / 高效运转"),
        CorePoint(kind: .politics,
                  prompt: "经济全球化的影响与应对。",
                  answer: "影响：机遇与挑战并存，促进资源配置与贸易发展，也加剧不平衡与风险传导。\n应对：坚持对外开放，维护多边贸易体制，增强自主创新能力，推动构建人类命运共同体。",
                  hint: "答题角度：利弊两面 + 开放 / 创新 / 多边 / 共同体"),

        // 历史
        CorePoint(kind: .history,
                  prompt: "辛亥革命的历史意义是什么？",
                  answer: "① 推翻清王朝统治，结束君主专制制度。\n② 建立中华民国，颁布《中华民国临时约法》。\n③ 传播民主共和理念。\n④ 推动民族资本主义发展。\n⑤ 局限：未改变半殖民地半封建社会性质。",
                  hint: "答题角度：政治 / 制度 / 思想 / 经济 / 局限"),
        CorePoint(kind: .history,
                  prompt: "五四运动的历史意义是什么？",
                  answer: "① 是一场彻底反帝反封建的爱国革命运动。\n② 促进马克思主义传播。\n③ 工人阶级登上政治舞台。\n④ 是中国新民主主义革命的开端。",
                  hint: "答题角度：性质 / 思想 / 阶级 / 开端"),
        CorePoint(kind: .history,
                  prompt: "新中国成立的历史意义是什么？",
                  answer: "① 结束半殖民地半封建社会历史。\n② 人民成为国家主人。\n③ 为国家富强和人民幸福奠定前提。\n④ 改变世界政治格局，鼓舞民族解放运动。",
                  hint: "答题角度：国内 / 人民 / 发展 / 国际"),
        CorePoint(kind: .history,
                  prompt: "改革开放的历史意义是什么？",
                  answer: "① 极大解放和发展社会生产力。\n② 人民生活显著改善。\n③ 综合国力显著增强。\n④ 开辟中国特色社会主义道路。",
                  hint: "答题角度：生产力 / 生活 / 国力 / 道路"),
        CorePoint(kind: .history,
                  prompt: "工业革命产生了哪些影响？",
                  answer: "① 生产力飞跃。\n② 生产方式与组织形式变化。\n③ 城市化与社会结构变化。\n④ 世界市场形成。\n⑤ 带来环境污染与贫富分化。",
                  hint: "答题角度：生产力 / 生产组织 / 社会 / 世界市场 / 问题"),
        CorePoint(kind: .history,
                  prompt: "二战后世界格局是怎样演变的？",
                  answer: "① 雅尔塔体系形成，出现两极格局。\n② 欧洲联合、日本崛起。\n③ 第三世界兴起。\n④ 苏联解体，两极格局终结。\n⑤ 多极化趋势加强。",
                  hint: "答题角度：两极 / 多力量 / 第三世界 / 解体 / 多极化"),

        // 地理
        CorePoint(kind: .geography,
                  prompt: "西北地区荒漠化的成因与治理措施。",
                  answer: "自然：气候干旱、大风频繁、植被稀少、沙质沉积物多。\n人为：过度开垦、过度放牧、过度樵采、水资源利用不当。\n治理：退耕还林还草、合理放牧、营造防护林、节水灌溉、生态移民。",
                  hint: "答题角度：自然四因 + 人为四因 + 生物 / 工程 / 管理措施"),
        CorePoint(kind: .geography,
                  prompt: "长江中下游洪涝灾害的成因与治理。",
                  answer: "自然：降水集中且多暴雨、地势低平、水系发达、河道弯曲。\n人为：围湖造田、植被破坏、城市硬化。\n治理：退耕还湖、加固堤坝、疏浚河道、建设分洪区、植树造林。",
                  hint: "答题角度：气候 / 地形 / 水系 + 人类活动 + 工程 / 生物措施"),
        CorePoint(kind: .geography,
                  prompt: "产业转移对转入地和转出地的影响。",
                  answer: "转入地：促进就业与工业化，带动经济发展；但可能带来污染和资源压力。\n转出地：促进产业升级；但短期就业压力增大。\n措施：加强环保准入、完善基础设施、提升劳动力素质。",
                  hint: "答题角度：转入地利弊 + 转出地利弊 + 对策"),
        CorePoint(kind: .geography,
                  prompt: "城市化过程中常见的问题与对策。",
                  answer: "问题：交通拥堵、住房紧张、环境污染、就业困难。\n对策：合理规划城市布局、发展公共交通、建设卫星城、加强环境治理、完善公共服务。",
                  hint: "答题角度：四类问题 + 规划 / 交通 / 卫星城 / 环境 / 服务"),
        CorePoint(kind: .geography,
                  prompt: "影响农业区位的自然与社会经济因素。",
                  answer: "自然：气候、地形、土壤、水源。\n社会经济：市场、交通、劳动力、政策、技术。",
                  hint: "答题角度：自然四因素 + 社会经济五因素"),
        CorePoint(kind: .geography,
                  prompt: "资源枯竭型城市如何实现转型？",
                  answer: "① 调整产业结构，发展接续产业。\n② 治理生态环境。\n③ 完善基础设施。\n④ 加强职业技能培训。\n⑤ 争取政策支持。",
                  hint: "答题角度：产业 / 生态 / 设施 / 人 / 政策")
    ]

    private static func corePoints() -> [FragmentStudyItem] {
        corePointsSeed.enumerated().map { index, point in
            FragmentStudyItem(
                id: "core:\(point.kind.rawValue):\(index)",
                kind: point.kind,
                prompt: point.prompt,
                answer: point.answer,
                hint: point.hint,
                gapPrompt: point.prompt,
                audioText: point.answer,
                note: "核心大题要点"
            )
        }
    }
}