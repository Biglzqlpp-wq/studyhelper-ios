import Foundation

/// 词汇数据分两层：
/// 1. `Resources/Vocab/words_<字母>.json`：完整高考词表，按首字母分组存放、按组懒加载。
/// 2. `curated`：165 个精讲词，带完整音标 / 词性 / 释义 / 1–2 句例句，整条覆盖同名条目。
///
/// 刻意不做在线词库：断网也能背；分组资源缺失时只退化成精讲词表，不会白屏。
/// 每行格式：`单词|音标|词性|中文释义|例句`，正文里不允许出现 `|`。
/// 第二句例句放在 `VocabExtras`，按单词补齐。
struct VocabWord: Identifiable, Hashable {
    let id: String
    let word: String
    let phonetic: String
    let pos: String
    let cn: String
    let examples: [String]

    /// 主例句，供旧调用点沿用。
    var example: String { examples.first ?? "" }

    init(word: String, phonetic: String, pos: String, cn: String, examples: [String], id: String? = nil) {
        self.id = id ?? word.lowercased()
        self.word = word
        self.phonetic = phonetic
        self.pos = pos
        self.cn = cn
        self.examples = examples.filter { !$0.isEmpty }
    }
}

enum VocabLibrary {
    /// 精讲词表（165 词，含 1–2 句例句）。
    ///
    /// 它同时是分组资源的覆盖层：同一个词在 JSON 里缺音标 / 释义 / 例句时，
    /// 用这里的完整版本顶上；JSON 整体缺失时也只退化成这 165 词，不会白屏。
    static let curated: [VocabWord] = raw
        .split(separator: "\n")
        .compactMap { line -> VocabWord? in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 5 else { return nil }
            let word = parts[0].trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, !word.hasPrefix("#") else { return nil }
            var examples = [parts[4]]
            if let second = VocabExtras.second(for: word), !second.isEmpty {
                examples.append(second)
            }
            return VocabWord(word: word,
                             phonetic: parts[1],
                             pos: parts[2],
                             cn: parts[3],
                             examples: examples)
        }

    static let curatedByID: [String: VocabWord] = Dictionary(
        curated.map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    /// 分组键：a…z 与 other（非字母开头）。
    static let groupKeys: [String] = (97...122).map { String(UnicodeScalar($0)!) } + ["other"]

    /// 已加载分组的内存缓存；只有被用到的分组才会读盘解析。
    private static var groupCache: [String: [VocabWord]] = [:]
    private static var merged: [VocabWord]?

    /// 全量词表（按 a…z、other 顺序拼起来），供进度计算与统计使用。
    static var words: [VocabWord] { allWords }

    static var allWords: [VocabWord] {
        if let merged { return merged }
        var all: [VocabWord] = []
        for key in groupKeys {
            all.append(contentsOf: group(key))
        }
        merged = all
        return all
    }

    static var byID: [String: VocabWord] {
        Dictionary(allWords.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 单词所属分组。
    static func groupKey(for word: String) -> String {
        guard let first = word.lowercased().unicodeScalars.first,
              first.value >= 97, first.value <= 122 else { return "other" }
        return String(Character(first))
    }

    /// 按组取词：优先读 `Resources/Vocab/words_<key>.json`，再用精讲词覆盖。
    static func group(_ key: String) -> [VocabWord] {
        if let cached = groupCache[key] { return cached }
        let list = loadGroup(key)
        groupCache[key] = list
        return list
    }

    private static func loadGroup(_ key: String) -> [VocabWord] {
        let curatedInGroup = curated.filter { groupKey(for: $0.word) == key }
        let rows = jsonRows(key)

        var order: [String] = []
        var map: [String: VocabWord] = [:]
        for row in rows {
            guard let word = row["w"] as? String else { continue }
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let examples = (row["ex"] as? [String]) ?? []
            let parsed = VocabWord(word: trimmed,
                                   phonetic: row["ipa"] as? String ?? "",
                                   pos: row["pos"] as? String ?? "",
                                   cn: row["cn"] as? String ?? "",
                                   examples: examples)
            if map[parsed.id] == nil { order.append(parsed.id) }
            map[parsed.id] = parsed
        }

        // 精讲词整条覆盖，保证 165 词的例句与释义不被精简版冲掉。
        for word in curatedInGroup {
            if map[word.id] == nil { order.append(word.id) }
            map[word.id] = word
        }

        // 内容热更新：服务端下发的词库叠加。同名以内置/精讲为准，只补新词。
        for word in ContentCache.shared.cachedVocabWords() where groupKey(for: word.word) == key {
            if map[word.id] == nil {
                order.append(word.id)
                map[word.id] = word
            }
        }

        return order.compactMap { map[$0] }
    }

    /// 内容同步写入新词库后调用，清掉内存缓存，下一次进入词库页生效。
    static func invalidateContentCache() {
        groupCache.removeAll()
        merged = nil
    }

    private static func jsonRows(_ key: String) -> [[String: Any]] {
        let name = "words_\(key)"
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Vocab")
                ?? Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return rows
    }

    private static let raw = """
# 单词|音标|词性|释义|例句
abandon|/əˈbændən/|v.|放弃；抛弃|They had to abandon the plan.
ability|/əˈbɪləti/|n.|能力；才能|She has the ability to lead.
absolute|/ˈæbsəluːt/|adj.|绝对的；完全的|I have absolute trust in him.
absorb|/əbˈzɔːb/|v.|吸收；理解|Plants absorb water from the soil.
abstract|/ˈæbstrækt/|adj.|抽象的|Beauty is an abstract idea.
academic|/ˌækəˈdemɪk/|adj.|学术的|His academic record is excellent.
accept|/əkˈsept/|v.|接受；认可|I accept your apology.
access|/ˈækses/|n.|通道；使用权|Students have free access to the library.
accident|/ˈæksɪdənt/|n.|事故；意外|The accident happened at night.
accompany|/əˈkʌmpəni/|v.|陪伴；伴随|She will accompany me to the station.
accomplish|/əˈkʌmplɪʃ/|v.|完成；实现|We accomplished the task on time.
account|/əˈkaʊnt/|n.|账户；描述|Please check your bank account.
accurate|/ˈækjərət/|adj.|准确的|The data is accurate.
achieve|/əˈtʃiːv/|v.|达到；取得|He achieved his goal at last.
acknowledge|/əkˈnɒlɪdʒ/|v.|承认；确认|She acknowledged her mistake.
acquire|/əˈkwaɪə(r)/|v.|获得；习得|Children acquire language quickly.
adapt|/əˈdæpt/|v.|适应；改编|It takes time to adapt to a new school.
adequate|/ˈædɪkwət/|adj.|足够的；适当的|We have adequate food for the trip.
adjust|/əˈdʒʌst/|v.|调整；适应|Please adjust the volume.
admire|/ədˈmaɪə(r)/|v.|钦佩；欣赏|I admire her courage.
admit|/ədˈmɪt/|v.|承认；准许进入|He admitted that he was wrong.
adopt|/əˈdɒpt/|v.|采用；收养|They adopted a new method.
advance|/ədˈvɑːns/|v.|前进；推进|Science advances year by year.
advantage|/ədˈvɑːntɪdʒ/|n.|优势；有利条件|Small classes have many advantages.
adventure|/ədˈventʃə(r)/|n.|冒险|The trip turned into an adventure.
advertise|/ˈædvətaɪz/|v.|做广告；宣传|They advertise the product online.
affect|/əˈfekt/|v.|影响|Noise can affect your sleep.
afford|/əˈfɔːd/|v.|买得起；负担得起|I cannot afford a new laptop.
agenda|/əˈdʒendə/|n.|议程|What is on the agenda today?
aggressive|/əˈɡresɪv/|adj.|好斗的；积极进取的|He has an aggressive style.
agriculture|/ˈæɡrɪkʌltʃə(r)/|n.|农业|Agriculture is vital to the region.
alarm|/əˈlɑːm/|n.|警报；闹钟|The alarm woke me at six.
alternative|/ɔːlˈtɜːnətɪv/|n.|替代方案|We need an alternative plan.
amount|/əˈmaʊnt/|n.|数量；总额|A large amount of water was wasted.
ancient|/ˈeɪnʃənt/|adj.|古代的|They study ancient history.
announce|/əˈnaʊns/|v.|宣布|The school announced the result.
anxious|/ˈæŋkʃəs/|adj.|焦虑的；渴望的|She felt anxious before the exam.
apologize|/əˈpɒlədʒaɪz/|v.|道歉|You should apologize to her.
apparent|/əˈpærənt/|adj.|明显的|It was apparent that he was tired.
appeal|/əˈpiːl/|v.|吸引；呼吁|The idea appeals to young people.
appear|/əˈpɪə(r)/|v.|出现；似乎|A rainbow appeared after the rain.
appetite|/ˈæpɪtaɪt/|n.|食欲；欲望|I lost my appetite this morning.
apply|/əˈplaɪ/|v.|申请；应用|She applied for a scholarship.
appreciate|/əˈpriːʃieɪt/|v.|感激；欣赏|I appreciate your help.
approach|/əˈprəʊtʃ/|n.|方法；接近|We tried a different approach.
appropriate|/əˈprəʊpriət/|adj.|适当的|Wear appropriate clothes.
approve|/əˈpruːv/|v.|批准；赞成|My parents approve of the trip.
argue|/ˈɑːɡjuː/|v.|争论；论证|They argued about the plan.
arrange|/əˈreɪndʒ/|v.|安排；整理|I arranged a meeting for Monday.
arrest|/əˈrest/|v.|逮捕|The police arrested two men.
artificial|/ˌɑːtɪˈfɪʃl/|adj.|人造的|Artificial light hurts sleep.
ashamed|/əˈʃeɪmd/|adj.|羞愧的|He was ashamed of his lie.
aspect|/ˈæspekt/|n.|方面|Consider every aspect of the problem.
assess|/əˈses/|v.|评估|Teachers assess our progress monthly.
assist|/əˈsɪst/|v.|帮助|A nurse assisted the doctor.
associate|/əˈsəʊʃieɪt/|v.|联想；联系|We associate red with danger.
assume|/əˈsjuːm/|v.|假定；承担|Do not assume that he agrees.
attach|/əˈtætʃ/|v.|附上；连接|Please attach the file to the email.
attack|/əˈtæk/|v.|攻击|The dog may attack strangers.
attempt|/əˈtempt/|n.|尝试|He made one last attempt.
attend|/əˈtend/|v.|出席；照料|I attend class every morning.
attitude|/ˈætɪtjuːd/|n.|态度|A positive attitude helps a lot.
attract|/əˈtrækt/|v.|吸引|The show attracted many visitors.
audience|/ˈɔːdiəns/|n.|观众|The audience clapped loudly.
authority|/ɔːˈθɒrəti/|n.|权威；当局|The local authority made the rule.
available|/əˈveɪləbl/|adj.|可用的；有空的|Is the room available tonight?
average|/ˈævərɪdʒ/|adj.|平均的|The average score was 82.
avoid|/əˈvɔɪd/|v.|避免|Avoid staying up too late.
aware|/əˈweə(r)/|adj.|意识到的|Are you aware of the risk?
balance|/ˈbæləns/|n.|平衡|Keep a balance between work and rest.
barrier|/ˈbæriə(r)/|n.|障碍|Language can be a barrier.
behave|/bɪˈheɪv/|v.|表现；举止|He behaved well in class.
belief|/bɪˈliːf/|n.|信念；相信|She has a strong belief in herself.
benefit|/ˈbenɪfɪt/|n.|益处|Reading brings lasting benefits.
blame|/bleɪm/|v.|责备|Do not blame others for your mistakes.
boost|/buːst/|v.|促进；提高|Exercise boosts your mood.
bother|/ˈbɒðə(r)/|v.|打扰；费心|Sorry to bother you so late.
branch|/brɑːntʃ/|n.|树枝；分支|The bank opened a new branch.
brief|/briːf/|adj.|简短的|He gave a brief introduction.
brilliant|/ˈbrɪliənt/|adj.|杰出的；明亮的|That was a brilliant idea.
budget|/ˈbʌdʒɪt/|n.|预算|We must keep to the budget.
burden|/ˈbɜːdn/|n.|负担|Too much homework is a burden.
calculate|/ˈkælkjuleɪt/|v.|计算|Calculate the total cost first.
campaign|/kæmˈpeɪn/|n.|运动；活动|They started a reading campaign.
cancel|/ˈkænsl/|v.|取消|The match was cancelled.
candidate|/ˈkændɪdət/|n.|候选人；考生|Each candidate gave a short talk.
capable|/ˈkeɪpəbl/|adj.|有能力的|She is capable of solving it alone.
capture|/ˈkæptʃə(r)/|v.|捕获；记录|The photo captured the moment.
career|/kəˈrɪə(r)/|n.|职业|He chose a career in medicine.
casual|/ˈkæʒuəl/|adj.|随意的|Casual clothes are fine here.
cautious|/ˈkɔːʃəs/|adj.|谨慎的|Be cautious with new offers.
celebrate|/ˈselɪbreɪt/|v.|庆祝|We celebrated her birthday.
challenge|/ˈtʃælɪndʒ/|n.|挑战|The exam is a real challenge.
character|/ˈkærəktə(r)/|n.|性格；角色|Honesty is part of his character.
charge|/tʃɑːdʒ/|v.|收费；充电|They charge ten yuan for parking.
chemical|/ˈkemɪkl/|adj.|化学的|Chemical waste must be handled carefully.
circumstance|/ˈsɜːkəmstəns/|n.|情况；环境|Under no circumstance should you give up.
civil|/ˈsɪvl/|adj.|公民的；民用的|He works as a civil engineer.
claim|/kleɪm/|v.|声称；索取|He claims to know the answer.
classify|/ˈklæsɪfaɪ/|v.|分类|Classify the words by topic.
climate|/ˈklaɪmət/|n.|气候|The climate here is mild.
collapse|/kəˈlæps/|v.|倒塌；崩溃|The old bridge collapsed.
combine|/kəmˈbaɪn/|v.|结合|Combine study with exercise.
comment|/ˈkɒment/|n.|评论|She left a helpful comment.
commercial|/kəˈmɜːʃl/|adj.|商业的|The film was a commercial success.
commit|/kəˈmɪt/|v.|承诺；犯（罪）|He committed to a daily plan.
communicate|/kəˈmjuːnɪkeɪt/|v.|交流|We communicate mostly by message.
compare|/kəmˈpeə(r)/|v.|比较|Compare the two answers.
compete|/kəmˈpiːt/|v.|竞争|Ten teams competed for the cup.
complain|/kəmˈpleɪn/|v.|抱怨；投诉|He complains about the noise.
complex|/ˈkɒmpleks/|adj.|复杂的|The problem is more complex than it looks.
concentrate|/ˈkɒnsntreɪt/|v.|集中（注意力）|I cannot concentrate in a noisy room.
conclude|/kənˈkluːd/|v.|总结；结束|We concluded the meeting at five.
conduct|/kənˈdʌkt/|v.|进行；指挥|They conducted a survey.
confidence|/ˈkɒnfɪdəns/|n.|信心|Practice builds confidence.
confirm|/kənˈfɜːm/|v.|确认|Please confirm the time by noon.
conflict|/ˈkɒnflɪkt/|n.|冲突|There is a conflict between the two plans.
confuse|/kənˈfjuːz/|v.|使困惑|The instructions confused me.
connect|/kəˈnekt/|v.|连接；联系|Connect the phone to the charger.
conscious|/ˈkɒnʃəs/|adj.|有意识的；察觉的|He was conscious of the danger.
consequence|/ˈkɒnsɪkwəns/|n.|结果；后果|Think about the consequences first.
consider|/kənˈsɪdə(r)/|v.|考虑；认为|Consider taking a short break.
consist|/kənˈsɪst/|v.|由…组成|The team consists of six students.
constant|/ˈkɒnstənt/|adj.|持续的；不变的|Constant practice makes progress.
construct|/kənˈstrʌkt/|v.|建造；构建|They constructed a new lab.
consult|/kənˈsʌlt/|v.|咨询；查阅|Consult a dictionary when unsure.
consume|/kənˈsjuːm/|v.|消耗；消费|This machine consumes little power.
contain|/kənˈteɪn/|v.|包含|The book contains ten chapters.
contemporary|/kənˈtemprəri/|adj.|当代的|She studies contemporary art.
content|/ˈkɒntent/|n.|内容|The content of the lesson is clear.
context|/ˈkɒntekst/|n.|语境；背景|Guess the meaning from context.
contribute|/kənˈtrɪbjuːt/|v.|贡献；促成|Everyone contributed an idea.
convenient|/kənˈviːniənt/|adj.|方便的|Is Friday convenient for you?
convince|/kənˈvɪns/|v.|说服；使信服|He convinced me to try again.
cooperate|/kəʊˈɒpəreɪt/|v.|合作|The two classes cooperated well.
cope|/kəʊp/|v.|应对；处理|How do you cope with stress?
count|/kaʊnt/|v.|计数；重要|Every minute counts.
courage|/ˈkʌrɪdʒ/|n.|勇气|It takes courage to say no.
crisis|/ˈkraɪsɪs/|n.|危机|The team handled the crisis well.
critical|/ˈkrɪtɪkl/|adj.|关键的；批判的|Sleep is critical to memory.
criticize|/ˈkrɪtɪsaɪz/|v.|批评|Do not criticize before you understand.
cure|/kjʊə(r)/|v.|治愈|The medicine cured his cough.
curious|/ˈkjʊəriəs/|adj.|好奇的|He is curious about everything.
cynical|/ˈsɪnɪkl/|adj.|愤世嫉俗的|Try not to sound cynical.
declare|/dɪˈkleə(r)/|v.|宣布；声明|They declared the results public.
decline|/dɪˈklaɪn/|v.|下降；婉拒|Sales declined last month.
dedicate|/ˈdedɪkeɪt/|v.|奉献；致力于|She dedicated years to research.
defeat|/dɪˈfiːt/|v.|击败|Our team defeated theirs.
defend|/dɪˈfend/|v.|保卫；辩护|He defended his point of view.
define|/dɪˈfaɪn/|v.|定义|Define the term in one sentence.
delay|/dɪˈleɪ/|v.|延迟|The flight was delayed again.
deliver|/dɪˈlɪvə(r)/|v.|递送；发表|Deliver the report before Friday.
demand|/dɪˈmɑːnd/|n.|需求；要求|The demand for tutors is rising.
demonstrate|/ˈdemənstreɪt/|v.|证明；演示|The data demonstrates the trend.
deny|/dɪˈnaɪ/|v.|否认|He denied breaking the rule.
depend|/dɪˈpend/|v.|依靠；取决于|It depends on the weather.
describe|/dɪˈskraɪb/|v.|描述|Describe what you saw.
deserve|/dɪˈzɜːv/|v.|值得|You deserve a rest.
desire|/dɪˈzaɪə(r)/|n.|渴望|He has a strong desire to win.
despite|/dɪˈspaɪt/|prep.|尽管|Despite the rain we went out.
destroy|/dɪˈstrɔɪ/|v.|摧毁|Fire destroyed the old house.
determine|/dɪˈtɜːmɪn/|v.|决定；确定|The test will determine your level.
develop|/dɪˈveləp/|v.|发展；开发|Develop a habit of reading.
device|/dɪˈvaɪs/|n.|装置；设备|Put the device away while studying.
devote|/dɪˈvəʊt/|v.|投入；献身|He devotes an hour to English daily.
"""

    // 词库数量以实际解析结果为准，避免手改行数时对不上。
    static var count: Int { allWords.count }

    /// 解析出的词条里，例句为空的条数（用于交付自检）。
    static var exampleMissing: Int { allWords.filter { $0.examples.isEmpty }.count }
}
