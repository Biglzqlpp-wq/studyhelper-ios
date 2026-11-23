import Foundation

/// 每日名句：按自然日稳定轮换，内置一份兜底，服务端可通过内容热更新覆盖。
///
/// 稳定性规则：
/// - 当天首次取句后把名句内容与日期写入本机偏好；同一天再次进入直接复用。
/// - 换天时从词库中排除最近 14 天出现过的句子，再按日期序号取模，避免短期重复。
/// - 服务端下发的名句集不为空时优先使用；没有则回退到内置名句。
struct DailyQuote: Identifiable, Hashable {
    let id: String
    let text: String
    let source: String
    let author: String
    let detail: String
    let fromServer: Bool

    /// 出处单行展示：作者 + 篇目（篇目自带书名号时不重复添加）。
    var sourceLine: String {
        let a = author.trimmingCharacters(in: .whitespaces)
        let s = source.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return s }
        if s.isEmpty { return a }
        return a + s
    }
}

enum QuoteLibrary {
    private static let pinKey = "quote.pin"
    private static let historyKey = "quote.history"
    private static let historyLimit = 14

    /// 当天的名句。同一自然日内多次调用返回同一条（即使当天服务端更新了句库也不换）。
    static func today(_ now: Date = Date()) -> DailyQuote {
        let day = VocabDate.key(now)
        let defaults = UserDefaults.standard

        // 已固化当天名句：按内容还原，保证一天之内绝对不变。
        if let pin = defaults.dictionary(forKey: pinKey),
           pin["day"] as? String == day,
           let text = pin["text"] as? String, !text.isEmpty {
            return DailyQuote(id: pin["id"] as? String ?? "pinned",
                              text: text,
                              source: pin["source"] as? String ?? "",
                              author: pin["author"] as? String ?? "",
                              detail: pin["detail"] as? String ?? "",
                              fromServer: pin["server"] as? Bool ?? false)
        }

        let all = library()
        guard !all.isEmpty else { return placeholder }

        let history = defaults.stringArray(forKey: historyKey) ?? []
        var candidates = all
        if all.count > 1 {
            let window = min(historyLimit, all.count - 1)
            let recent = Set(history.suffix(window))
            let filtered = all.filter { !recent.contains($0.id) }
            if !filtered.isEmpty { candidates = filtered }
        }

        let ordinal = dayOrdinal(now)
        let index = ((ordinal % candidates.count) + candidates.count) % candidates.count
        let chosen = candidates[index]

        var nextHistory = history
        nextHistory.append(chosen.id)
        if nextHistory.count > historyLimit {
            nextHistory = Array(nextHistory.suffix(historyLimit))
        }
        defaults.set(nextHistory, forKey: historyKey)
        defaults.set(["day": day,
                      "id": chosen.id,
                      "text": chosen.text,
                      "source": chosen.source,
                      "author": chosen.author,
                      "detail": chosen.detail,
                      "server": chosen.fromServer] as [String: Any], forKey: pinKey)
        return chosen
    }

    /// 当前可用名句集：服务端缓存优先，否则内置。
    static func library() -> [DailyQuote] {
        let remote = ContentCache.shared.cachedQuotes()
        return remote.isEmpty ? builtIn : remote
    }

    private static func dayOrdinal(_ now: Date) -> Int {
        let cal = Calendar.current
        let base = cal.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? now
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: base),
                                  to: cal.startOfDay(for: now)).day ?? 0
    }

    private static let placeholder = DailyQuote(
        id: "placeholder",
        text: "今天也要好好读书。",
        source: "",
        author: "",
        detail: "",
        fromServer: false
    )

    // MARK: - 内置名句（均为公有领域古诗文，断网可用）

    private static let builtIn: [DailyQuote] = raw.enumerated().map { index, item in
        DailyQuote(id: String(format: "builtin-%02d", index + 1),
                   text: item.text,
                   source: item.source,
                   author: item.author,
                   detail: item.detail,
                   fromServer: false)
    }

    private struct Seed {
        let text: String
        let source: String
        let author: String
        let detail: String
    }

    private static let raw: [Seed] = [
        Seed(text: "学而不思则罔，思而不学则殆。",
             source: "《论语·为政》", author: "孔子",
             detail: "只读书不思考会迷惑，只空想不读书也危险，强调学习与思考必须结合。"),
        Seed(text: "三人行，必有我师焉。",
             source: "《论语·述而》", author: "孔子",
             detail: "几个人同行，其中一定有可以做我老师的人，提醒随时向他人学习长处。"),
        Seed(text: "知之者不如好之者，好之者不如乐之者。",
             source: "《论语·雍也》", author: "孔子",
             detail: "懂得不如喜爱，喜爱不如以此为乐，说明兴趣是最好的老师。"),
        Seed(text: "工欲善其事，必先利其器。",
             source: "《论语·卫灵公》", author: "孔子",
             detail: "工匠要做好活，先要磨快工具，比喻做事之前先做好准备。"),
        Seed(text: "温故而知新，可以为师矣。",
             source: "《论语·为政》", author: "孔子",
             detail: "复习旧知识能有新的体会，就具备了做老师的条件。"),
        Seed(text: "敏而好学，不耻下问。",
             source: "《论语·公冶长》", author: "孔子",
             detail: "聪明又爱学习，向不如自己的人请教也不觉得羞耻。"),
        Seed(text: "学而不厌，诲人不倦。",
             source: "《论语·述而》", author: "孔子",
             detail: "学习永不满足，教导别人从不疲倦。"),
        Seed(text: "千里之行，始于足下。",
             source: "《老子》第六十四章", author: "老子",
             detail: "再远的路也从脚下的第一步开始，重在立即行动。"),
        Seed(text: "天行健，君子以自强不息。",
             source: "《周易·乾》", author: "",
             detail: "天体运行刚健不息，君子应效法它不断奋发图强。"),
        Seed(text: "地势坤，君子以厚德载物。",
             source: "《周易·坤》", author: "",
             detail: "大地宽厚承载万物，君子应以深厚的品德包容一切。"),
        Seed(text: "生于忧患，死于安乐。",
             source: "《孟子·告子下》", author: "孟子",
             detail: "忧患使人奋发生存，安逸享乐使人衰败消亡。"),
        Seed(text: "不积跬步，无以至千里。",
             source: "《荀子·劝学》", author: "荀子",
             detail: "不一步步积累，就到不了千里之外，强调积累的重要。"),
        Seed(text: "锲而不舍，金石可镂。",
             source: "《荀子·劝学》", author: "荀子",
             detail: "坚持雕刻不停止，金石也能刻穿，比喻持之以恒必有成效。"),
        Seed(text: "博学之，审问之，慎思之，明辨之，笃行之。",
             source: "《礼记·中庸》", author: "",
             detail: "学习要广博、要追问、要慎思、要明辨，最后切实去做。"),
        Seed(text: "苟日新，日日新，又日新。",
             source: "《礼记·大学》", author: "",
             detail: "每天都要有新的进步，不断更新自己。"),
        Seed(text: "吾生也有涯，而知也无涯。",
             source: "《庄子·养生主》", author: "庄子",
             detail: "生命有限而知识无穷，提醒要有选择、有重点地学习。"),
        Seed(text: "业精于勤，荒于嬉。",
             source: "《进学解》", author: "韩愈",
             detail: "学业因勤奋而精进，因玩乐而荒废。"),
        Seed(text: "读书破万卷，下笔如有神。",
             source: "《奉赠韦左丞丈二十二韵》", author: "杜甫",
             detail: "书读得多，写起文章来就像有神助。"),
        Seed(text: "纸上得来终觉浅，绝知此事要躬行。",
             source: "《冬夜读书示子聿》", author: "陆游",
             detail: "书本上得来的知识终究浅显，真正弄懂还要亲自实践。"),
        Seed(text: "问渠那得清如许？为有源头活水来。",
             source: "《观书有感》", author: "朱熹",
             detail: "池塘清澈是因为有活水注入，比喻不断读书汲取新知。"),
        Seed(text: "读书之法，在循序而渐进，熟读而精思。",
             source: "《读书之要》", author: "朱熹",
             detail: "读书要按顺序逐步深入，反复读、认真想。"),
        Seed(text: "会当凌绝顶，一览众山小。",
             source: "《望岳》", author: "杜甫",
             detail: "登上最高峰，群山都显得渺小，比喻志向高远。"),
        Seed(text: "长风破浪会有时，直挂云帆济沧海。",
             source: "《行路难》", author: "李白",
             detail: "总有乘风破浪的一天，表达对未来的信心。"),
        Seed(text: "天生我材必有用，千金散尽还复来。",
             source: "《将进酒》", author: "李白",
             detail: "上天生我必有用途，表达自信与豁达。"),
        Seed(text: "山重水复疑无路，柳暗花明又一村。",
             source: "《游山西村》", author: "陆游",
             detail: "看似无路时往往出现转机，提醒困境中不要放弃。"),
        Seed(text: "欲穷千里目，更上一层楼。",
             source: "《登鹳雀楼》", author: "王之涣",
             detail: "想看得更远就要登得更高，比喻不断进取。"),
        Seed(text: "不畏浮云遮望眼，自缘身在最高层。",
             source: "《登飞来峰》", author: "王安石",
             detail: "不怕浮云遮住视线，因为站在最高处，比喻站位决定眼界。"),
        Seed(text: "千磨万击还坚劲，任尔东西南北风。",
             source: "《竹石》", author: "郑燮",
             detail: "经历磨难依然坚韧，比喻坚定不屈的品格。"),
        Seed(text: "沉舟侧畔千帆过，病树前头万木春。",
             source: "《酬乐天扬州初逢席上见赠》", author: "刘禹锡",
             detail: "新事物终将取代旧事物，前景依然光明。"),
        Seed(text: "海内存知己，天涯若比邻。",
             source: "《送杜少府之任蜀州》", author: "王勃",
             detail: "只要知己在心，远隔天涯也像近邻。"),
        Seed(text: "但愿人长久，千里共婵娟。",
             source: "《水调歌头》", author: "苏轼",
             detail: "祝愿亲人平安长久，虽相隔千里也能共享一轮明月。"),
        Seed(text: "先天下之忧而忧，后天下之乐而乐。",
             source: "《岳阳楼记》", author: "范仲淹",
             detail: "把国家和百姓的忧乐放在个人忧乐之前。"),
        Seed(text: "非淡泊无以明志，非宁静无以致远。",
             source: "《诫子书》", author: "诸葛亮",
             detail: "不淡泊名利就难以明确志向，不静心就难以走得更远。"),
        Seed(text: "静以修身，俭以养德。",
             source: "《诫子书》", author: "诸葛亮",
             detail: "以宁静修养身心，以节俭培养品德。"),
        Seed(text: "路漫漫其修远兮，吾将上下而求索。",
             source: "《离骚》", author: "屈原",
             detail: "前路漫长，我将不懈地探索追求。"),
        Seed(text: "少壮不努力，老大徒伤悲。",
             source: "《长歌行》", author: "汉乐府",
             detail: "年轻时不努力，年老时只能白白悲伤。"),
        Seed(text: "黑发不知勤学早，白首方悔读书迟。",
             source: "《劝学》", author: "颜真卿",
             detail: "年少不知及早勤学，白头才后悔读书太晚。"),
        Seed(text: "盛年不重来，一日难再晨。",
             source: "《杂诗》", author: "陶渊明",
             detail: "壮年不会重来，一天没有第二个早晨，劝人珍惜时间。"),
        Seed(text: "及时当勉励，岁月不待人。",
             source: "《杂诗》", author: "陶渊明",
             detail: "应当及时努力，岁月不会停下来等人。")
    ]
}
