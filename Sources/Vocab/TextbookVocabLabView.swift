import SwiftUI
import PhotosUI

// MARK: - 教材单元词库（与 Windows FocusLock 同步：人教版 / 外研版 / 译林版 / 高考高频）

struct TextbookWordItem: Identifiable, Hashable {
    let id: String
    let word: String
    let cn: String
    let phonetic: String
    let example: String

    init(word: String, cn: String) {
        self.id = word.lowercased()
        self.word = word
        self.cn = cn
        if let hit = VocabLibrary.byID[word.lowercased()] {
            self.phonetic = hit.phonetic
            self.example = hit.example
        } else {
            self.phonetic = ""
            self.example = ""
        }
    }
}

struct TextbookUnit: Identifiable, Hashable {
    let id: String
    let name: String
    let pairs: [(String, String)]

    static func == (lhs: TextbookUnit, rhs: TextbookUnit) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var words: [TextbookWordItem] {
        pairs.map { TextbookWordItem(word: $0.0, cn: $0.1) }
    }
}

struct TextbookVolume: Identifiable, Hashable {
    let id: String
    let name: String
    let units: [TextbookUnit]
}

struct TextbookEdition: Identifiable, Hashable {
    let id: String
    let name: String
    let volumes: [TextbookVolume]
}

enum TextbookVocabCatalog {
    static let editions: [TextbookEdition] = [
        TextbookEdition(id: "pep", name: "人教版", volumes: [
            TextbookVolume(id: "pep-b1", name: "必修一", units: [
                TextbookUnit(id: "pep-b1-u1", name: "Unit 1 Teenage Life", pairs: [
                    ("teenager","青少年"),("ballet","芭蕾舞"),("volunteer","志愿者"),("debate","辩论"),("prefer","更喜欢"),
                    ("content","满足的；内容"),("suitable","适合的"),("challenge","挑战"),("advance","前进；进步"),("responsible","负责的"),
                    ("recommend","推荐"),("schedule","日程安排"),("fluent","流利的"),("graduate","毕业"),("addicted","上瘾的")
                ]),
                TextbookUnit(id: "pep-b1-u2", name: "Unit 2 Travelling Around", pairs: [
                    ("travel","旅行"),("destination","目的地"),("journey","旅程"),("ancient","古代的"),("palace","宫殿"),
                    ("landscape","风景"),("souvenir","纪念品"),("transport","运输"),("accommodation","住宿"),("adventure","冒险"),
                    ("architecture","建筑设计"),("brochure","小册子"),("civilisation","文明"),("economy","经济"),("unique","独特的")
                ]),
                TextbookUnit(id: "pep-b1-u3", name: "Unit 3 Sports and Fitness", pairs: [
                    ("athlete","运动员"),("champion","冠军"),("medal","奖牌"),("fitness","健康"),("injury","受伤"),
                    ("strength","力量"),("coach","教练"),("determination","决心"),("victory","胜利"),("compete","竞争"),
                    ("graceful","优雅的"),("audience","观众"),("positive","积极的"),("stress","压力"),("master","掌握；大师")
                ]),
                TextbookUnit(id: "pep-b1-u4", name: "Unit 4 Natural Disasters", pairs: [
                    ("disaster","灾难"),("earthquake","地震"),("flood","洪水"),("rescue","营救"),("shelter","避难所"),
                    ("destroy","摧毁"),("survivor","幸存者"),("damage","损害"),("emergency","紧急情况"),("volcano","火山"),
                    ("affect","影响"),("bury","埋葬"),("breathe","呼吸"),("effort","努力"),("supply","补给；供应")
                ]),
                TextbookUnit(id: "pep-b1-u5", name: "Unit 5 Languages Around the World", pairs: [
                    ("language","语言"),("culture","文化"),("translate","翻译"),("dialect","方言"),("official","官方的"),
                    ("symbol","符号"),("communicate","交流"),("heritage","遗产"),("alphabet","字母表"),("character","汉字；性格"),
                    ("appreciate","欣赏；感激"),("global","全球的"),("struggle","挣扎；奋斗"),("specific","具体的"),("variety","多样性")
                ])
            ]),
            TextbookVolume(id: "pep-b2", name: "必修二", units: [
                TextbookUnit(id: "pep-b2-u1", name: "Unit 1 Cultural Heritage", pairs: [
                    ("heritage","遗产"),("relic","遗迹"),("preserve","保护"),("restore","修复"),("monument","纪念碑"),
                    ("promote","促进；推广"),("application","申请"),("balance","平衡"),("proposal","提议"),("establish","建立"),
                    ("prevent","阻止"),("contribute","贡献"),("attempt","尝试"),("worthwhile","值得的"),("tradition","传统")
                ]),
                TextbookUnit(id: "pep-b2-u2", name: "Unit 2 Wildlife Protection", pairs: [
                    ("wildlife","野生动物"),("species","物种"),("endangered","濒危的"),("habitat","栖息地"),("reserve","保护区"),
                    ("extinct","灭绝的"),("illegal","非法的"),("ecology","生态"),("measure","措施"),("authority","官方；权威"),
                    ("harmony","和谐"),("reduce","减少"),("threat","威胁"),("aware","意识到的"),("recover","恢复")
                ]),
                TextbookUnit(id: "pep-b2-u3", name: "Unit 3 The Internet", pairs: [
                    ("blog","博客"),("engine","引擎"),("convenient","方便的"),("benefit","益处"),("distance","距离"),
                    ("inspire","激励"),("access","通道；使用权"),("charity","慈善"),("tough","艰难的"),("function","功能"),
                    ("confirm","确认"),("account","账户"),("privacy","隐私"),("target","目标"),("particular","特别的")
                ]),
                TextbookUnit(id: "pep-b2-u4", name: "Unit 4 History and Traditions", pairs: [
                    ("kingdom","王国"),("chief","主要的；首领"),("puzzle","谜；使困惑"),("belong","属于"),("defence","防御"),
                    ("legal","合法的"),("surround","围绕"),("evidence","证据"),("achievement","成就"),("location","位置"),
                    ("conquer","征服"),("fascinating","迷人的"),("announce","宣布"),("approach","方法；接近"),("generous","慷慨的")
                ]),
                TextbookUnit(id: "pep-b2-u5", name: "Unit 5 Music", pairs: [
                    ("classical","古典的"),("energy","能量"),("soul","灵魂"),("virtual","虚拟的"),("opportunity","机会"),
                    ("perform","表演"),("ordinary","普通的"),("enable","使能够"),("prove","证明"),("award","奖品；授予"),
                    ("original","原创的"),("phenomenon","现象"),("stage","舞台；阶段"),("relief","宽慰"),("equipment","设备")
                ])
            ]),
            TextbookVolume(id: "pep-b3", name: "必修三", units: [
                TextbookUnit(id: "pep-b3-u1", name: "Unit 1 Festivals and Celebrations", pairs: [
                    ("festival","节日"),("celebrate","庆祝"),("custom","习俗"),("tradition","传统"),("harvest","收获"),
                    ("origin","起源"),("figure","人物；数字"),("gather","聚集"),("grateful","感激的"),("feature","特征"),
                    ("decorate","装饰"),("significant","重要的"),("commercial","商业的"),("reflect","反映"),("atmosphere","气氛")
                ]),
                TextbookUnit(id: "pep-b3-u2", name: "Unit 2 Morals and Virtues", pairs: [
                    ("moral","道德的"),("virtue","美德"),("dilemma","困境"),("entrust","委托"),("marriage","婚姻"),
                    ("majority","大多数"),("complain","抱怨"),("respond","回应"),("scholarship","奖学金"),("reject","拒绝"),
                    ("appoint","任命"),("elect","选举"),("tend","照料；倾向"),("publish","出版"),("retire","退休")
                ]),
                TextbookUnit(id: "pep-b3-u3", name: "Unit 3 Diverse Cultures", pairs: [
                    ("diverse","多样的"),("fortune","运气；财富"),("admit","承认；准许进入"),("definitely","肯定地"),("occur","发生"),
                    ("mission","使命"),("district","地区"),("seek","寻找"),("earn","挣得"),("select","选择"),
                    ("journal","日志；期刊"),("claim","声称"),("series","系列"),("escape","逃跑"),("climate","气候")
                ]),
                TextbookUnit(id: "pep-b3-u4", name: "Unit 4 Space Exploration", pairs: [
                    ("astronaut","宇航员"),("procedure","程序"),("mental","精神的"),("intelligent","聪明的"),("gravity","重力"),
                    ("vehicle","交通工具"),("universe","宇宙"),("determined","坚决的"),("launch","发射"),("orbit","轨道"),
                    ("mankind","人类"),("agency","机构"),("transmit","传输"),("signal","信号"),("independent","独立的")
                ]),
                TextbookUnit(id: "pep-b3-u5", name: "Unit 5 The Value of Money", pairs: [
                    ("basis","基础"),("loan","贷款"),("plastic","塑料"),("apologise","道歉"),("ignore","忽视"),
                    ("judge","判断；法官"),("scene","场景"),("bet","打赌"),("servant","仆人"),("sail","航行"),
                    ("spot","发现；地点"),("patience","耐心"),("indicate","表明"),("postpone","推迟"),("maintain","维持")
                ])
            ]),
            TextbookVolume(id: "pep-xb1", name: "选择性必修一", units: [
                TextbookUnit(id: "pep-xb1-u1", name: "Unit 1 People of Achievement", pairs: [
                    ("vital","至关重要的"),("committed","尽心尽力的"),("academy","研究院"),("objective","客观的；目标"),("evaluate","评估"),
                    ("distinct","明显的"),("obtain","获得"),("acknowledge","承认"),("defeat","击败"),("analyse","分析"),
                    ("apparently","显然"),("scientific","科学的"),("conclusion","结论"),("circumstance","环境；情况"),("passion","激情")
                ]),
                TextbookUnit(id: "pep-xb1-u2", name: "Unit 2 Looking into the Future", pairs: [
                    ("persuade","劝说"),("switch","开关；转换"),("distant","遥远的"),("secure","安全的"),("automatic","自动的"),
                    ("integrate","整合"),("efficient","高效的"),("routine","常规"),("preference","偏好"),("instant","立即的"),
                    ("command","命令"),("obey","服从"),("warning","警告"),("constant","持续的"),("potential","潜力")
                ]),
                TextbookUnit(id: "pep-xb1-u3", name: "Unit 3 Fascinating Parks", pairs: [
                    ("buffet","连续猛击"),("edge","边缘"),("valley","山谷"),("vast","辽阔的"),("territory","领土"),
                    ("ban","禁止"),("boundary","边界"),("visible","可见的"),("accompany","陪伴"),("adopt","收养；采纳"),
                    ("bless","祝福"),("prohibit","禁止"),("stretch","伸展"),("rewarding","值得的"),("appeal","吸引；呼吁")
                ]),
                TextbookUnit(id: "pep-xb1-u4", name: "Unit 4 Body Language", pairs: [
                    ("interaction","互动"),("vary","变化"),("appropriate","恰当的"),("approve","赞成"),("demonstrate","证明；演示"),
                    ("witness","目击"),("employ","雇用；使用"),("identical","完全相同的"),("interpret","解释；口译"),("differ","不同"),
                    ("favour","偏爱；帮助"),("barrier","障碍"),("reliable","可靠的"),("incident","事件"),("distinguish","区分")
                ]),
                TextbookUnit(id: "pep-xb1-u5", name: "Unit 5 Working the Land", pairs: [
                    ("hybrid","杂交的"),("devote","奉献"),("shortage","短缺"),("tackle","解决"),("crisis","危机"),
                    ("boost","促进；提高"),("yield","产量；屈服"),("convince","使信服"),("characteristic","特征"),("attain","获得"),
                    ("conventional","传统的"),("assumption","假设"),("overcome","克服"),("expand","扩大"),("estimate","估计")
                ])
            ]),
            TextbookVolume(id: "pep-xb2", name: "选择性必修二", units: [
                TextbookUnit(id: "pep-xb2-u1", name: "Unit 1 Science and Scientists", pairs: [
                    ("severe","严重的"),("contradictory","矛盾的"),("infection","感染"),("subscribe","订阅；赞同"),("proof","证据"),
                    ("multiple","多种的"),("household","家庭"),("suspect","怀疑"),("blame","责备"),("handle","处理"),
                    ("intervention","干预"),("link","联系"),("raw","生的；原始的"),("substantial","大量的"),("decrease","减少")
                ]),
                TextbookUnit(id: "pep-xb2-u2", name: "Unit 2 Bridging Cultures", pairs: [
                    ("complex","复杂的"),("recall","回忆"),("qualification","资格"),("ambition","抱负"),("adaptation","适应"),
                    ("comfort","安慰"),("tutor","导师"),("cite","引用"),("participation","参与"),("presentation","展示"),
                    ("engage","参与；吸引"),("involve","包含"),("messenger","信使"),("edition","版本"),("culture shock","文化冲击")
                ]),
                TextbookUnit(id: "pep-xb2-u3", name: "Unit 3 Food and Culture", pairs: [
                    ("prior","先前的"),("consist","组成"),("recipe","食谱"),("bold","大胆的"),("chef","主厨"),
                    ("stuff","东西；塞满"),("slice","薄片"),("elegant","优雅的"),("exceptional","杰出的"),("minimum","最小值"),
                    ("consume","消耗"),("temper","脾气"),("vegetarian","素食者"),("category","类别"),("quantity","数量")
                ]),
                TextbookUnit(id: "pep-xb2-u4", name: "Unit 4 Journey Across a Vast Land", pairs: [
                    ("airline","航空公司"),("bay","海湾"),("craft","手艺；飞船"),("antique","古董"),("pleasant","令人愉快的"),
                    ("arise","出现"),("massive","巨大的"),("literally","字面上"),("breath","呼吸"),("bound","必定的；开往"),
                    ("scenery","风景"),("awesome","极好的"),("highlight","亮点"),("freeze","结冰"),("anticipate","预料")
                ]),
                TextbookUnit(id: "pep-xb2-u5", name: "Unit 5 First Aid", pairs: [
                    ("technique","技术"),("leaflet","传单"),("organ","器官"),("ray","光线"),("sense","感觉"),
                    ("radiation","辐射"),("acid","酸"),("minor","轻微的"),("layer","层"),("electric","电的"),
                    ("victim","受害者"),("swollen","肿胀的"),("nerve","神经"),("fabric","织物"),("urgent","紧急的")
                ])
            ]),
            TextbookVolume(id: "pep-xb3", name: "选择性必修三", units: [
                TextbookUnit(id: "pep-xb3-u1", name: "Unit 1 Art", pairs: [
                    ("precise","精确的"),("realistic","现实的"),("primitive","原始的"),("dimension","维度"),("influential","有影响力的"),
                    ("reputation","声誉"),("noble","高尚的"),("rank","等级"),("purchase","购买"),("mythology","神话"),
                    ("client","客户"),("emerge","出现"),("sunrise","日出"),("convey","传达"),("subjective","主观的")
                ]),
                TextbookUnit(id: "pep-xb3-u2", name: "Unit 2 Healthy Lifestyle", pairs: [
                    ("tobacco","烟草"),("alcohol","酒精"),("abuse","滥用"),("physical","身体的"),("dominate","支配"),
                    ("repeatedly","反复地"),("psychology","心理学"),("cue","提示"),("reward","奖励"),("rely","依赖"),
                    ("facilitate","促进"),("examine","检查"),("negative","消极的"),("discipline","纪律"),("pessimistic","悲观的")
                ]),
                TextbookUnit(id: "pep-xb3-u3", name: "Unit 3 Environmental Protection", pairs: [
                    ("graph","图表"),("emission","排放"),("melt","融化"),("starve","挨饿"),("seal","海豹；密封"),
                    ("ecology","生态"),("release","释放"),("carbon","碳"),("habitable","宜居的"),("sustain","维持"),
                    ("comprehensive","全面的"),("worldwide","全球的"),("trend","趋势"),("frequently","频繁地"),("broadcast","广播")
                ]),
                TextbookUnit(id: "pep-xb3-u4", name: "Unit 4 Adversity and Courage", pairs: [
                    ("adversity","逆境"),("wage","工资"),("bitter","苦的；严寒的"),("expedition","探险"),("endurance","耐力"),
                    ("vigour","活力"),("qualified","合格的"),("enthusiastic","热情的"),("aboard","在船上"),("assign","分配"),
                    ("envy","嫉妒"),("sink","下沉"),("abandon","放弃"),("belongings","财物"),("miserable","悲惨的")
                ]),
                TextbookUnit(id: "pep-xb3-u5", name: "Unit 5 Poems", pairs: [
                    ("drama","戏剧"),("sorrow","悲伤"),("imagery","意象"),("literary","文学的"),("rhyme","押韵"),
                    ("rhythm","节奏"),("nursery","托儿所"),("folk","民间的"),("diamond","钻石"),("recite","背诵"),
                    ("amateur","业余的"),("mood","情绪"),("tease","取笑"),("format","格式"),("sympathy","同情")
                ])
            ]),
            TextbookVolume(id: "pep-xb4", name: "选择性必修四", units: [
                TextbookUnit(id: "pep-xb4-u1", name: "Unit 1 Science Fiction", pairs: [
                    ("fiction","小说"),("bonus","奖金"),("ridiculous","荒谬的"),("integrity","诚实；完整"),("dignity","尊严"),
                    ("salary","薪水"),("absurd","荒唐的"),("appointment","预约"),("nail","钉子；指甲"),("guilty","内疚的"),
                    ("suspend","暂停"),("ladder","梯子"),("dismiss","解雇；驳回"),("declare","宣布"),("saleswoman","女售货员")
                ]),
                TextbookUnit(id: "pep-xb4-u2", name: "Unit 2 Iconic Attractions", pairs: [
                    ("iconic","标志性的"),("foundation","基础"),("political","政治的"),("equator","赤道"),("barbecue","烧烤"),
                    ("bakery","面包店"),("joint","联合的；关节"),("butcher","屠夫"),("premier","首要的"),("herb","草药"),
                    ("straightforward","坦率的"),("minister","部长"),("frog","青蛙"),("arrow","箭"),("entitle","使享有权利")
                ]),
                TextbookUnit(id: "pep-xb4-u3", name: "Unit 3 Sea Exploration", pairs: [
                    ("tale","故事"),("merchant","商人"),("extend","延伸"),("negotiate","谈判"),("fleet","舰队"),
                    ("behold","看见"),("league","联盟"),("royal","皇家的"),("spice","香料"),("withdraw","撤回"),
                    ("channel","频道；海峡"),("maritime","海事的"),("bond","纽带"),("politics","政治"),("profession","职业")
                ])
            ])
        ]),
        TextbookEdition(id: "fltrp", name: "外研版", volumes: [
            TextbookVolume(id: "fltrp-b1", name: "必修一", units: [
                TextbookUnit(id: "fltrp-b1-u1", name: "Unit 1 A new start", pairs: [
                    ("campus","校园"),("curious","好奇的"),("impression","印象"),("tradition","传统"),("facility","设施"),
                    ("eagerness","渴望"),("explore","探索"),("engine","引擎"),("collection","收集"),("organise","组织"),
                    ("breathe","呼吸"),("panic","恐慌"),("challenge","挑战"),("pressure","压力"),("confident","自信的")
                ]),
                TextbookUnit(id: "fltrp-b1-u2", name: "Unit 2 Exploring English", pairs: [
                    ("title","标题"),("behavior","行为"),("confusing","令人困惑的"),("unique","独特的"),("alarm","警报"),
                    ("reflect","反映"),("creativity","创造力"),("visible","可见的"),("creative","有创造力的"),("type","类型"),
                    ("unfamiliar","不熟悉的"),("contact","联系"),("likely","可能的"),("addition","增加"),("resource","资源")
                ]),
                TextbookUnit(id: "fltrp-b1-u3", name: "Unit 3 Family matters", pairs: [
                    ("approach","接近；方法"),("chat","聊天"),("focus","聚焦"),("career","职业"),("lawyer","律师"),
                    ("assume","假设"),("respect","尊重"),("studio","工作室"),("court","法庭"),("ignore","忽视"),
                    ("professional","专业的"),("suit","适合"),("talent","天赋"),("option","选择"),("generation","一代")
                ])
            ]),
            TextbookVolume(id: "fltrp-b2", name: "必修二", units: [
                TextbookUnit(id: "fltrp-b2-u1", name: "Unit 1 Food for thought", pairs: [
                    ("marriage","婚姻"),("typical","典型的"),("suffer","遭受"),("horrible","可怕的"),("gather","聚集"),
                    ("bite","咬"),("poison","毒药"),("symbol","象征"),("opinion","观点"),("function","功能"),
                    ("download","下载"),("related","相关的"),("diet","饮食"),("addict","上瘾者"),("manner","方式；礼貌")
                ]),
                TextbookUnit(id: "fltrp-b2-u2", name: "Unit 2 Let us celebrate", pairs: [
                    ("honour","荣誉"),("dragon","龙"),("lunar","农历的"),("poet","诗人"),("harvest","收获"),
                    ("decoration","装饰"),("freedom","自由"),("participate","参加"),("vote","投票"),("regardless","不管"),
                    ("inequality","不平等"),("fantasy","幻想"),("novel","小说"),("limitless","无限的"),("regular","定期的")
                ])
            ])
        ]),
        TextbookEdition(id: "yilin", name: "译林版", volumes: [
            TextbookVolume(id: "yilin-b1", name: "必修一", units: [
                TextbookUnit(id: "yilin-b1-u1", name: "Unit 1 Back to school", pairs: [
                    ("potential","潜力"),("senior","高中的"),("path","道路"),("challenge","挑战"),("thinking","思考"),
                    ("positive","积极的"),("opportunity","机会"),("acquire","获得"),("effort","努力"),("advance","进步"),
                    ("amazing","惊人的"),("confidence","信心"),("resource","资源"),("facility","设施"),("equal","平等的")
                ]),
                TextbookUnit(id: "yilin-b1-u2", name: "Unit 2 Let us talk teens", pairs: [
                    ("nest","巢"),("roof","屋顶"),("battle","战斗"),("argument","争论"),("teenager","青少年"),
                    ("tension","紧张"),("anxious","焦虑的"),("rate","速度；比率"),("spot","地点"),("target","目标"),
                    ("anger","愤怒"),("mental","精神的"),("adult","成年人"),("desire","渴望"),("shoot","快速成长")
                ])
            ])
        ]),
        TextbookEdition(id: "gaokao", name: "高考高频专项", volumes: [
            TextbookVolume(id: "gk-core", name: "完形与阅读核心", units: [
                TextbookUnit(id: "gk-u1", name: "熟词生义高频", pairs: [
                    ("address","处理；演讲"),("course","一道菜；进程"),("cover","报道；足以支付"),("develop","患病；冲洗"),("digest","领会；消化"),
                    ("dismiss","不予考虑；解散"),("employ","采用；雇用"),("engage","吸引；占用"),("feature","以…为特色"),("observe","遵守；庆祝"),
                    ("present","呈现；出席的"),("promise","有…的希望"),("reserve","预订；保留"),("strike","突然想到；打动"),("fix","确定；凝视")
                ]),
                TextbookUnit(id: "gk-u2", name: "读后续写动作与情绪", pairs: [
                    ("tremble","颤抖"),("whisper","低语"),("glance","瞥一眼"),("stare","凝视"),("hesitate","犹豫"),
                    ("gasp","倒抽一口气"),("sob","啜泣"),("grin","露齿而笑"),("sigh","叹气"),("freeze","僵住"),
                    ("relieved","如释重负的"),("overwhelmed","不知所措的"),("desperate","绝望的"),("ashamed","羞愧的"),("thrilled","非常兴奋的")
                ])
            ])
        ])
    ]
}

// MARK: - 心理学四阶科学检验视图（米勒组块 → 辨认提取 → JOL 元认知校准 → 拼写产出+RT → +3 延迟重测）

struct TextbookVocabLabView: View {
    @EnvironmentObject private var store: LocalStore

    @AppStorage("todayos.vocab.edition") private var editionID: String = "pep"
    @AppStorage("todayos.vocab.volume") private var volumeID: String = "pep-b1"
    @AppStorage("todayos.vocab.unit") private var unitID: String = "pep-b1-u1"
    @AppStorage("todayos.vocab.chunkSize") private var chunkSize: Int = 7

    private enum Phase { case browse, testing, report }
    private enum TestStage: Int { case recognition = 1, jol = 2, production = 3 }
    private struct PsychStep: Identifiable {
        let id = UUID()
        let item: TextbookWordItem
        let stage: TestStage
        var isRetest: Bool = false
        var reason: String = ""
    }

    @State private var phase: Phase = .browse
    @State private var steps: [PsychStep] = []
    @State private var cursor: Int = 0
    @State private var options: [TextbookWordItem] = []
    @State private var stepStart: Date = Date()
    @State private var jolChoice: String? = nil
    @State private var spellInput: String = ""
    @State private var feedbackText: String? = nil
    @State private var feedbackOK: Bool = true
    @State private var overconfident: [String] = []
    @State private var slowWords: [String] = []
    @State private var wrongWords: [String] = []
    @State private var passedWords: Set<String> = []
    @State private var rtSamples: [Double] = []
    @State private var sessionWords: [TextbookWordItem] = []
    @State private var sessionRun=UUID()
    @State private var sessionOwner=""
    @State private var sessionUnit=""
    @State private var sessionDay=""
    @State private var vocabProofImage: UIImage? = nil

    private var currentEdition: TextbookEdition {
        TextbookVocabCatalog.editions.first(where: { $0.id == editionID }) ?? TextbookVocabCatalog.editions[0]
    }
    private var currentVolume: TextbookVolume {
        currentEdition.volumes.first(where: { $0.id == volumeID }) ?? currentEdition.volumes[0]
    }
    private var currentUnit: TextbookUnit {
        currentVolume.units.first(where: { $0.id == unitID }) ?? currentVolume.units[0]
    }

    var body: some View {
        LSPage(no: "15B", en: "TEXTBOOK VOCAB", title: "教材单元背词与心理学检验",
               subtitle: "按教材版本 / 册次 / 单元精确选词 · 米勒 7 词组块 · 辨认 → JOL 信心校准 → 拼写耗时 → +3 延迟重测",
               sideTop: currentEdition.name, sideBottom: "\(currentUnit.words.count) WORDS") {
            switch phase {
            case .browse:
                selectorSection
                unitPreviewSection
            case .testing:
                testingSection
            case .report:
                reportSection
            }
        }
        .onChange(of:store.spaceID) { _,_ in
            phase = .browse;sessionOwner="";vocabProofImage=nil
            steps=[];sessionWords=[];cursor=0;feedbackText=nil
            wrongWords=[];passedWords=[];slowWords=[];overconfident=[];spellInput=""
        }
    }

    private var selectorSection: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("1. 选择教材、册次与单元")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)

                // 教材版本
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.sm) {
                        ForEach(TextbookVocabCatalog.editions) { ed in
                            let on = ed.id == currentEdition.id
                            Button(ed.name) {
                                editionID = ed.id
                                volumeID = ed.volumes[0].id
                                unitID = ed.volumes[0].units[0].id
                            }
                            .font(.system(size: 12.5, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? .white : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                            .background(on ? DS.Palette.accent : DS.Palette.card3)
                            .clipShape(Capsule())
                        }
                    }
                }

                // 册次
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(currentEdition.volumes) { vol in
                            let on = vol.id == currentVolume.id
                            Button(vol.name) {
                                volumeID = vol.id
                                unitID = vol.units[0].id
                            }
                            .font(.system(size: 12, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Color.black : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                            .background(on ? DS.Palette.brass : DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                    }
                }

                // 单元列表
                Menu {
                    ForEach(currentVolume.units) { u in
                        Button { unitID = u.id } label: {
                            Label(u.name, systemImage: u.id == currentUnit.id ? "checkmark" : "book.closed")
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "bookmark.fill").foregroundStyle(DS.Palette.accent)
                        Text(currentUnit.name).font(.subheadline.weight(.bold)).foregroundStyle(DS.Palette.text1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(DS.Palette.text3)
                    }
                    .padding(DS.Spacing.control)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }

                // 认知组块大小（米勒 7±2 法则）
                HStack(spacing: DS.Spacing.sm) {
                    Text("单组词量").font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.text3)
                    ForEach([(7, "7 词(推荐)"), (10, "10 词"), (99, "整单元")], id: \.0) { pair in
                        let on = chunkSize == pair.0
                        Button(pair.1) { chunkSize = pair.0 }
                            .font(.system(size: 11.5, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? .white : DS.Palette.text2)
                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.xs)
                            .background(on ? DS.Palette.accent : DS.Palette.card3)
                            .clipShape(Capsule())
                    }
                }

                Button {
                    DSHaptics.tap()
                    beginPsychSession(words: Array(currentUnit.words.shuffled().prefix(chunkSize)))
                } label: {
                    HStack {
                        Image(systemName: "brain.head.profile")
                        Text("开始心理学四阶检验（\(min(chunkSize, currentUnit.words.count)) 词）").bold()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.white)
                    .background(DS.Palette.accent)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .buttonStyle(.plain)

                NavigationLink {
                    VocabWorksheetView(
                        editionName: currentEdition.name,
                        volume: currentVolume,
                        unit: currentUnit
                    )
                } label: {
                    HStack {
                        Image(systemName: "doc.text.fill")
                        Text("生成单页 A4 检测单 (.docx) 与二刷闭环").font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(DS.Palette.brass)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var unitPreviewSection: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Text("本单元词表预习（轻点发音）").font(.subheadline.weight(.bold)).foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("\(currentUnit.words.count) 词").font(.caption.monospaced()).foregroundStyle(DS.Palette.brass)
                }
                ForEach(currentUnit.words) { item in
                    Button {
                        SpeechPlayer.shared.speak(item.word, style: .word)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                            Text(item.word).font(DS.Typography.body.weight(.bold)).foregroundStyle(DS.Palette.text1)
                            if !item.phonetic.isEmpty {
                                Text(item.phonetic).font(DS.Typography.micro).foregroundStyle(DS.Palette.text4)
                            }
                            Spacer()
                            Text(item.cn).font(DS.Typography.small).foregroundStyle(DS.Palette.text2).lineLimit(1)
                            Image(systemName: "speaker.wave.2.fill").font(.caption2).foregroundStyle(DS.Palette.brass)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.25)
                }
            }
        }
    }

    @ViewBuilder
    private var testingSection: some View {
        if steps.indices.contains(cursor) {
            let step = steps[cursor]
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    testingHeader(step: step)
                    switch step.stage {
                    case .recognition:
                        recognitionStageView(step: step)
                    case .jol:
                        jolStageView(step: step)
                    case .production:
                        productionStageView(step: step)
                    }
                    if let fb = feedbackText {
                        Text(fb)
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(feedbackOK ? DS.Palette.success : DS.Palette.danger)
                            .padding(DS.Spacing.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background((feedbackOK ? DS.Palette.success : DS.Palette.danger).opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                }
            }
        }
    }

    private func testingHeader(step: PsychStep) -> some View {
        let label: String = {
            switch step.stage {
            case .recognition: return "阶段 1/3 · 辨认提取（4 选 1）"
            case .jol: return "阶段 2/3 · 元认知信心校准（JOL）"
            case .production: return step.isRetest ? "微间隔延迟重测（+3 间隔巩固）" : "阶段 3/3 · 拼写产出（测提取耗时）"
            }
        }()
        let progress = Double(cursor) / Double(max(1, steps.count))
        return VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Text(label).font(.caption.weight(.bold)).foregroundStyle(DS.Palette.brass)
                Spacer()
                Text("\(cursor + 1)/\(steps.count)").font(.caption.monospaced()).foregroundStyle(DS.Palette.text3)
                Button("退出") { phase = .browse }.font(.caption).foregroundStyle(DS.Palette.text4)
            }
            ProgressView(value: progress).tint(DS.Palette.accent)
        }
    }

    private func recognitionStageView(step: PsychStep) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                Text(step.item.word).font(DS.Typography.display.weight(.bold)).foregroundStyle(DS.Palette.text1)
                Spacer()
                Button { SpeechPlayer.shared.speak(step.item.word, style: .word) } label: {
                    Image(systemName: "speaker.wave.2.fill").font(.title3).foregroundStyle(DS.Palette.brass)
                }
            }
            if !step.item.phonetic.isEmpty {
                Text(step.item.phonetic).font(.caption).foregroundStyle(DS.Palette.text3)
            }
            Text("凭第一反应选出正确中文释义（测试效应激活语义通道）")
                .font(.caption).foregroundStyle(DS.Palette.text3)
            ForEach(options) { opt in
                Button {
                    handleRecognition(chosen: opt, target: step.item)
                } label: {
                    Text(opt.cn)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DS.Palette.text1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(DS.Spacing.md)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func jolStageView(step: PsychStep) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                Text(step.item.cn).font(DS.Typography.title.weight(.bold)).foregroundStyle(DS.Palette.text1)
                Spacer()
                Button { SpeechPlayer.shared.speak(step.item.word, style: .word) } label: {
                    Label("听音", systemImage: "speaker.wave.2.fill").font(.caption.bold()).foregroundStyle(DS.Palette.brass)
                }
            }
            Text("先在脑中回想英文拼写，诚实评估把握度（破除「熟悉感错觉」）")
                .font(.caption).foregroundStyle(DS.Palette.text3)

            if jolChoice == nil {
                HStack(spacing: DS.Spacing.sm) {
                    jolButton(title: "很有把握", code: "high", tint: DS.Palette.success)
                    jolButton(title: "有点模糊", code: "mid", tint: DS.Palette.brass)
                    jolButton(title: "完全忘了", code: "low", tint: DS.Palette.danger)
                }
            } else {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("正确答案：\(step.item.word)").font(.title3.bold()).foregroundStyle(DS.Palette.brass)
                        if !step.item.example.isEmpty {
                            Text(step.item.example).font(.caption).foregroundStyle(DS.Palette.text3)
                        }
                    }
                    .padding(DS.Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                    HStack(spacing: DS.Spacing.control) {
                        Button("✓ 我刚才想对了") {
                            if jolChoice == "low" { scheduleRetest(item: step.item, reason: "低信心巩固") }
                            advanceStep()
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(.white)
                        .background(DS.Palette.success)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                        Button("✗ 其实想错了") {
                            if jolChoice == "high" && !overconfident.contains(step.item.word) {
                                overconfident.append(step.item.word)
                            }
                            if !wrongWords.contains(step.item.word) { wrongWords.append(step.item.word) }
                            scheduleRetest(item: step.item, reason: jolChoice == "high" ? "过度自信陷阱词" : "回忆失败")
                            advanceStep()
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(.white)
                        .background(DS.Palette.danger)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .font(.subheadline.bold())
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func jolButton(title: String, code: String, tint: Color) -> some View {
        Button(title) {
            DSHaptics.light()
            jolChoice = code
            if steps.indices.contains(cursor) {
                SpeechPlayer.shared.speak(steps[cursor].item.word, style: .word)
            }
        }
        .font(DS.Typography.small.weight(.bold))
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(tint.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
        .buttonStyle(.plain)
    }

    private func productionStageView(step: PsychStep) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                Text(step.item.cn).font(DS.Typography.title.weight(.bold)).foregroundStyle(DS.Palette.text1)
                Spacer()
                Button { SpeechPlayer.shared.speak(step.item.word, style: .word) } label: {
                    Label("再听一遍", systemImage: "speaker.wave.2.fill").font(.caption.bold()).foregroundStyle(DS.Palette.brass)
                }
            }
            Text("\(step.isRetest ? "【\(step.reason)】" : "")首字母 \(step.item.word.prefix(1)) · 共 \(step.item.word.count) 个字母")
                .font(.caption).foregroundStyle(DS.Palette.text3)

            TextField("输入完整英文拼写", text: $spellInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(DS.Spacing.md)
                .background(DS.Palette.card3)
                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                .onSubmit { submitSpell(step: step) }

            HStack(spacing: DS.Spacing.control) {
                Button("提交检验") { submitSpell(step: step) }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(.white)
                    .background(DS.Palette.accent)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                Button("忘了/看答案") { finishProduction(step: step, ok: false) }
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 112, height: 42)
                    .foregroundStyle(DS.Palette.text2)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
            }
            .buttonStyle(.plain)
        }
    }

    private var reportSection: some View {
        let avgRt = rtSamples.isEmpty ? "—" : String(format: "%.1fs", rtSamples.reduce(0, +) / Double(rtSamples.count))
        return DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("心理学四阶记忆体检报告")
                    .font(.headline)
                    .foregroundStyle(DS.Palette.brass)
                Text("\(currentEdition.name) · \(currentVolume.name) · \(currentUnit.name)")
                    .font(.caption).foregroundStyle(DS.Palette.text3)

                HStack(spacing: DS.Spacing.control) {
                    reportStat(title: "本轮拼对", val: "\(passedWords.count)/\(sessionWords.count)")
                    reportStat(title: "平均提取耗时", val: avgRt)
                    reportStat(title: "眼熟陷阱词", val: "\(overconfident.count)")
                }

                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("• 熟悉感错觉（高信心却答错）：\(overconfident.isEmpty ? "无（元认知校准准确）" : overconfident.joined(separator: ", "))")
                    Text("• 可再巩固（按词长参考用时）：\(slowWords.isEmpty ? "无" : slowWords.joined(separator: ", "))")
                    Text("• 已排入遗忘曲线巩固：\(wrongWords.isEmpty ? "全部通过" : wrongWords.joined(separator: ", "))")
                }
                .font(.caption)
                .foregroundStyle(DS.Palette.text2)

                if sessionOwner == store.spaceFileToken {
                    CompletionPhotoRow(item:CompletionPhotoTarget(owner:sessionOwner,unit:sessionUnit,day:sessionDay)) {
                        vocabProofImage=$0
                    }
                    .id(sessionOwner+"/"+sessionDay+"/"+sessionUnit)
                    .sheet(isPresented:Binding(get:{vocabProofImage != nil},set:{if !$0 {vocabProofImage=nil}})) {
                        if let img=vocabProofImage {
                            Image(uiImage:img).resizable().scaledToFit().padding()
                        }
                    }
                }

                HStack(spacing: DS.Spacing.control) {
                    if !wrongWords.isEmpty {
                        Button("专项重测薄弱词 (\(wrongWords.count))") {
                            let weak = sessionWords.filter { wrongWords.contains($0.word) }
                            beginPsychSession(words: weak)
                        }
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(.white)
                        .background(DS.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    Button("返回选单元") { phase = .browse }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(DS.Palette.text1)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func reportStat(title: String, val: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(title).font(DS.Typography.micro).foregroundStyle(DS.Palette.text3)
            Text(val).font(DS.Typography.reading.monospaced().weight(.bold)).foregroundStyle(DS.Palette.text1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.control)
        .background(DS.Palette.card3)
        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
    }

    // MARK: - 检验状态机逻辑

    private func beginPsychSession(words: [TextbookWordItem]) {
        guard !words.isEmpty else { return }
        sessionRun=UUID()
        sessionDay=TaskDate.dayKey(for:Date())
        sessionUnit=currentEdition.id+"/"+currentVolume.id+"/"+currentUnit.id
        sessionOwner=store.spaceFileToken
        vocabProofImage=nil
        sessionWords = words
        var built: [PsychStep] = []
        built.append(contentsOf: words.map { PsychStep(item: $0, stage: .recognition) })
        built.append(contentsOf: words.map { PsychStep(item: $0, stage: .jol) })
        built.append(contentsOf: words.map { PsychStep(item: $0, stage: .production) })
        steps = built
        cursor = 0
        overconfident = []
        slowWords = []
        wrongWords = []
        passedWords = []
        rtSamples = []
        phase = .testing
        prepareCurrentStep()
    }

    private func prepareCurrentStep() {
        jolChoice = nil
        spellInput = ""
        feedbackText = nil
        stepStart = Date()
        guard steps.indices.contains(cursor) else {
            phase = .report
            return
        }
        let step = steps[cursor]
        if step.stage == .recognition {
            let pool = currentUnit.words.filter { $0.id != step.item.id }.shuffled().prefix(3)
            options = ([step.item] + Array(pool)).shuffled()
            SpeechPlayer.shared.speak(step.item.word, style: .word)
        } else if step.stage == .production {
            SpeechPlayer.shared.speak(step.item.word, style: .word)
        }
    }

    private func scheduleRetest(item: TextbookWordItem, reason: String) {
        let hasUpcoming = steps.dropFirst(cursor + 1).contains { $0.item.id == item.id && $0.isRetest }
        guard !hasUpcoming else { return }
        let idx = min(steps.count, cursor + 4) // +3 间隔延迟重测
        steps.insert(PsychStep(item: item, stage: .production, isRetest: true, reason: reason), at: idx)
    }

    private func handleRecognition(chosen: TextbookWordItem, target: TextbookWordItem) {
        guard feedbackText==nil, sessionOwner==store.spaceFileToken,steps.indices.contains(cursor) else {return}
        let activeRun=sessionRun,activeIndex=cursor
        let rt = Date().timeIntervalSince(stepStart)
        rtSamples.append(rt)
        let ok = chosen.id == target.id
        feedbackOK = ok
        if ok {
            DSHaptics.light()
            feedbackText = String(format: "✓ 辨认准确（%.1fs）", rt)
        } else {
            DSHaptics.tap()
            if !wrongWords.contains(target.word) { wrongWords.append(target.word) }
            scheduleRetest(item: target, reason: "辨认混淆")
            feedbackText = "✗ 正确：\(target.cn)（已排入 +3 间隔延迟重测）"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 0.45 : 1.1)) {
            if activeRun==sessionRun && activeIndex==cursor && sessionOwner==store.spaceFileToken {advanceStep()}
        }
    }

    private func submitSpell(step: PsychStep) {
        let clean = spellInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return }
        finishProduction(step: step, ok: clean == step.item.word.lowercased())
    }

    private func finishProduction(step: PsychStep, ok: Bool) {
        guard feedbackText==nil, sessionOwner==store.spaceFileToken,steps.indices.contains(cursor) else {return}
        let activeRun=sessionRun,activeIndex=cursor
        let rt = Date().timeIntervalSince(stepStart)
        rtSamples.append(rt)
        let slow = ok && rt > max(5.0,2.75+0.45*Double(step.item.word.count))
        if slow && !slowWords.contains(step.item.word) { slowWords.append(step.item.word) }
        if ok {
            DSHaptics.success()
            passedWords.insert(step.item.word)
            feedbackOK = true
            feedbackText = String(format: "✓ 拼写正确（%.1fs%@）", rt, slow ? " · 偏慢需巩固" : " · 流畅提取")
        } else {
            DSHaptics.tap()
            passedWords.remove(step.item.word)
            if !wrongWords.contains(step.item.word) { wrongWords.append(step.item.word) }
            if !step.isRetest { scheduleRetest(item: step.item, reason: "拼写错误") }
            feedbackOK = false
            feedbackText = "✗ 正确拼写：\(step.item.word)（\(step.item.cn)）"
        }
        // 同步写入本机 VocabState 遗忘曲线
        var st = VocabState(raw: store.rawValue(forKey: "ios.vocab"))
        let ans: VocabAnswer = (ok && !slow) ? .known : (ok ? .fuzzy : .unknown)
        let vw = VocabWord(word: step.item.word, phonetic: step.item.phonetic, pos: "", cn: step.item.cn, examples: [step.item.example])
        st.record(vw, answer: ans, pool: .gaokao, today: VocabDate.key())
        store.setRawValue(st.payload, forKey: "ios.vocab")

        DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 0.65 : 1.35)) {
            if activeRun==sessionRun && activeIndex==cursor && sessionOwner==store.spaceFileToken {advanceStep()}
        }
    }

    private func advanceStep() {
        cursor += 1
        prepareCurrentStep()
    }
}
