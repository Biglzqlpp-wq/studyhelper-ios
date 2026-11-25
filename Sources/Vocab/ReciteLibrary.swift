import Foundation

struct RecitePassage: Identifiable, Equatable, Decodable {
    let id: String
    let title: String
    let author: String
    let dynasty: String
    /// 文 / 赋 / 诗 / 词 / 曲
    let category: String
    let paragraphs: [String]
    let guide: ReciteGuide
    let questions: [ReciteQuestion]

    var text: String { paragraphs.joined(separator: "\n") }
    var subtitle: String { "\(dynasty) · \(author)" }
}

struct ReciteGuide: Equatable, Decodable {
    /// 结构线索：先记骨架，再填句子。
    let structure: String
    /// 具体怎么背。
    let steps: [String]
    /// 默写易错字。
    let errors: [String]
}

struct ReciteQuestion: Identifiable, Equatable, Decodable {
    let id: String
    /// 高考式情景描述，空格用“___”占位。
    let prompt: String
    /// 标准答案（不含标点比对）。
    let answer: String
    /// 可选提示，如字数或首字。
    var hint: String = ""
}

extension ReciteQuestion {
    private enum CodingKeys: String, CodingKey {
        case id, prompt, answer, hint
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        prompt = try c.decode(String.self, forKey: .prompt)
        answer = try c.decode(String.self, forKey: .answer)
        hint = try c.decodeIfPresent(String.self, forKey: .hint) ?? ""
    }
}

/// 高中必备古诗文：篇目可选，每题都是高考情景默写口径。
///
/// 内容分三层：
/// - `builtins`：随安装包编译进来的 12 篇保底内容；
/// - `Resources/Recite/passages.json`：随包分发的完整篇库（离线种子）；
/// - 服务端 `recite.passages` 数据集：走内容热更新，按 id 覆盖前两层。
/// 任意一层缺失都只退回上一层，不会白屏。
enum ReciteLibrary {
    static let defaultSelection = ["quanxue", "chibifu", "niannujiao"]

    private static let builtins: [RecitePassage] = [
        RecitePassage(
            id: "quanxue",
            title: "劝学",
            author: "荀子",
            dynasty: "先秦",
            category: "文",
            paragraphs: [
                "君子曰：学不可以已。",
                "青，取之于蓝，而青于蓝；冰，水为之，而寒于水。木直中绳，輮以为轮，其曲中规。虽有槁暴，不复挺者，輮使之然也。故木受绳则直，金就砺则利，君子博学而日参省乎己，则知明而行无过矣。",
                "吾尝终日而思矣，不如须臾之所学也；吾尝跂而望矣，不如登高之博见也。登高而招，臂非加长也，而见者远；顺风而呼，声非加疾也，而闻者彰。假舆马者，非利足也，而致千里；假舟楫者，非能水也，而绝江河。君子生非异也，善假于物也。",
                "积土成山，风雨兴焉；积水成渊，蛟龙生焉；积善成德，而神明自得，圣心备焉。故不积跬步，无以至千里；不积小流，无以成江海。骐骥一跃，不能十步；驽马十驾，功在不舍。锲而舍之，朽木不折；锲而不舍，金石可镂。蚓无爪牙之利，筋骨之强，上食埃土，下饮黄泉，用心一也。蟹六跪而二螯，非蛇鳝之穴无可寄托者，用心躁也。"
            ],
            guide: ReciteGuide(
                structure: "三层递进：学习的意义（青出于蓝、冰寒于水）→ 学习的作用（登高、顺风、舆马、舟楫）→ 学习的方法与态度（积累、坚持、专一）。",
                steps: [
                    "先背每层的第一句，把“意义—作用—态度”三块骨架立住。",
                    "第二层连续四个比喻，按“登高 → 顺风 → 舆马 → 舟楫”的顺序串。",
                    "第三层用“积土、积水、积善”起头，再接“跬步、小流”的反面。",
                    "最后背蚯蚓与螃蟹的对比，专一与浮躁一眼区分。"
                ],
                errors: ["輮", "槁暴", "参省", "跂", "舆", "楫", "跬", "骐骥", "驽马", "锲", "镂", "螯", "鳝"]
            ),
            questions: [
                ReciteQuestion(id: "quanxue-q1",
                               prompt: "荀子在《劝学》中先用“青，取之于蓝，而青于蓝”说明学习能使人提高，接着用“___，___”两句，说明冰由水凝成却比水更冷，进一步论证同一道理。",
                               answer: "冰，水为之，而寒于水",
                               hint: "冰 / 水 / 寒"),
                ReciteQuestion(id: "quanxue-q2",
                               prompt: "《劝学》中强调君子与普通人本性并无差别，只是善于借助外物的两句是“___，___”。",
                               answer: "君子生非异也，善假于物也",
                               hint: "生非异 / 善假"),
                ReciteQuestion(id: "quanxue-q3",
                               prompt: "《劝学》中以雕刻为喻，正面强调只要坚持就能成功的两句是“___，___”。",
                               answer: "锲而不舍，金石可镂",
                               hint: "锲 / 镂"),
                ReciteQuestion(id: "quanxue-q4",
                               prompt: "《劝学》中从反面说明不积累半步就无法到达千里之外的两句是“___，___”。",
                               answer: "故不积跬步，无以至千里",
                               hint: "跬步 / 千里")
            ]
        ),
        RecitePassage(
            id: "shishuo",
            title: "师说",
            author: "韩愈",
            dynasty: "唐",
            category: "文",
            paragraphs: [
                "古之学者必有师。师者，所以传道受业解惑也。人非生而知之者，孰能无惑？惑而不从师，其为惑也，终不解矣。生乎吾前，其闻道也固先乎吾，吾从而师之；生乎吾后，其闻道也亦先乎吾，吾从而师之。吾师道也，夫庸知其年之先后生于吾乎？是故无贵无贱，无长无少，道之所存，师之所存也。",
                "嗟乎！师道之不传也久矣！欲人之无惑也难矣！古之圣人，其出人也远矣，犹且从师而问焉；今之众人，其下圣人也亦远矣，而耻学于师。是故圣益圣，愚益愚。圣人之所以为圣，愚人之所以为愚，其皆出于此乎？爱其子，择师而教之；于其身也，则耻师焉，惑矣。彼童子之师，授之书而习其句读者，非吾所谓传其道解其惑者也。句读之不知，惑之不解，或师焉，或不焉，小学而大遗，吾未见其明也。巫医乐师百工之人，不耻相师。士大夫之族，曰师曰弟子云者，则群聚而笑之。问之，则曰：“彼与彼年相若也，道相似也。位卑则足羞，官盛则近谀。”呜呼！师道之不复，可知矣。巫医乐师百工之人，君子不齿，今其智乃反不能及，其可怪也欤！",
                "圣人无常师。孔子师郯子、苌弘、师襄、老聃。郯子之徒，其贤不及孔子。孔子曰：三人行，则必有我师。是故弟子不必不如师，师不必贤于弟子，闻道有先后，术业有专攻，如是而已。",
                "李氏子蟠，年十七，好古文，六艺经传皆通习之，不拘于时，学于余。余嘉其能行古道，作《师说》以贻之。"
            ],
            guide: ReciteGuide(
                structure: "四段：为何要从师（师者传道受业）→ 批判耻学于师的风气 → 圣人无常师与弟子不必不如师 → 写作缘由（赠李蟠）。",
                steps: [
                    "第一段先记“师者，所以传道受业解惑也”这一定义句。",
                    "第二段抓三组对比：古之圣人 / 今之众人，爱其子 / 于其身，巫医乐师百工 / 士大夫。",
                    "第三段记孔子的例子和“闻道有先后，术业有专攻”的结论。",
                    "最后一段只记李蟠的身份与作者赠文的目的。"
                ],
                errors: ["受业", "孰", "庸", "嗟", "句读", "或不焉", "谀", "欤", "郯", "苌弘", "聃", "蟠", "贻"]
            ),
            questions: [
                ReciteQuestion(id: "shishuo-q1",
                               prompt: "《师说》中，韩愈用“___，___”两句概括老师的职责。",
                               answer: "师者，所以传道受业解惑也",
                               hint: "传道 / 受业 / 解惑"),
                ReciteQuestion(id: "shishuo-q2",
                               prompt: "《师说》中表明择师标准、认为道理在哪里老师就在哪里的两句是“___，___”。",
                               answer: "道之所存，师之所存也",
                               hint: "道之所存"),
                ReciteQuestion(id: "shishuo-q3",
                               prompt: "《师说》中，韩愈引用孔子的话“___，___”，说明几个人同行就一定有可以做老师的人。",
                               answer: "三人行，则必有我师",
                               hint: "三人行"),
                ReciteQuestion(id: "shishuo-q4",
                               prompt: "《师说》中，韩愈用“___，___”两句说明弟子不一定不如老师，老师也不一定比弟子贤能。",
                               answer: "弟子不必不如师，师不必贤于弟子",
                               hint: "不必不如 / 不必贤于")
            ]
        ),
        RecitePassage(
            id: "chibifu",
            title: "赤壁赋",
            author: "苏轼",
            dynasty: "宋",
            category: "赋",
            paragraphs: [
                "壬戌之秋，七月既望，苏子与客泛舟游于赤壁之下。清风徐来，水波不兴。举酒属客，诵明月之诗，歌窈窕之章。少焉，月出于东山之上，徘徊于斗牛之间。白露横江，水光接天。纵一苇之所如，凌万顷之茫然。浩浩乎如冯虚御风，而不知其所止；飘飘乎如遗世独立，羽化而登仙。",
                "于是饮酒乐甚，扣舷而歌之。歌曰：“桂棹兮兰桨，击空明兮溯流光。渺渺兮予怀，望美人兮天一方。”客有吹洞箫者，倚歌而和之。其声呜呜然，如怨如慕，如泣如诉，余音袅袅，不绝如缕。舞幽壑之潜蛟，泣孤舟之嫠妇。",
                "苏子愀然，正襟危坐而问客曰：“何为其然也？”客曰：“‘月明星稀，乌鹊南飞’，此非曹孟德之诗乎？西望夏口，东望武昌，山川相缪，郁乎苍苍，此非孟德之困于周郎者乎？方其破荆州，下江陵，顺流而东也，舳舻千里，旌旗蔽空，酾酒临江，横槊赋诗，固一世之雄也，而今安在哉？况吾与子渔樵于江渚之上，侣鱼虾而友麋鹿，驾一叶之扁舟，举匏樽以相属。寄蜉蝣于天地，渺沧海之一粟。哀吾生之须臾，羡长江之无穷。挟飞仙以遨游，抱明月而长终。知不可乎骤得，托遗响于悲风。”",
                "苏子曰：“客亦知夫水与月乎？逝者如斯，而未尝往也；盈虚者如彼，而卒莫消长也。盖将自其变者而观之，则天地曾不能以一瞬；自其不变者而观之，则物与我皆无尽也，而又何羡乎！且夫天地之间，物各有主，苟非吾之所有，虽一毫而莫取。惟江上之清风，与山间之明月，耳得之而为声，目遇之而成色，取之无禁，用之不竭，是造物者之无尽藏也，而吾与子之所共适。”",
                "客喜而笑，洗盏更酌。肴核既尽，杯盘狼籍。相与枕藉乎舟中，不知东方之既白。"
            ],
            guide: ReciteGuide(
                structure: "五段：夜游赤壁（景）→ 饮酒放歌（乐）→ 客叹人生短暂（悲）→ 苏子以水月说理（理）→ 转悲为喜（收）。",
                steps: [
                    "先记时间地点：“壬戌之秋，七月既望，苏子与客泛舟游于赤壁之下。”",
                    "第一段按“清风—月出—白露—一苇”的视线顺序背。",
                    "第二段抓箫声四句“如怨如慕，如泣如诉”，再接潜蛟与嫠妇。",
                    "第三段客的话按“曹孟德 → 吾与子 → 蜉蝣 → 长江”推进。",
                    "第四段苏子的回答抓“变 / 不变”与“清风明月”两大层。"
                ],
                errors: ["壬戌", "既望", "属客", "窈窕", "冯虚", "棹", "溯", "袅", "壑", "嫠", "愀", "缪", "舳舻", "酾", "槊", "匏樽", "蜉蝣", "须臾", "藏", "狼籍", "枕藉"]
            ),
            questions: [
                ReciteQuestion(id: "chibifu-q1",
                               prompt: "《赤壁赋》中，苏轼用“___，___”两句描写小船在浩渺江面上随意漂荡、自由自在。",
                               answer: "纵一苇之所如，凌万顷之茫然",
                               hint: "一苇 / 万顷"),
                ReciteQuestion(id: "chibifu-q2",
                               prompt: "《赤壁赋》中，客用“___，___”两句感叹人生短暂、羡慕长江无穷。",
                               answer: "哀吾生之须臾，羡长江之无穷",
                               hint: "须臾 / 无穷"),
                ReciteQuestion(id: "chibifu-q3",
                               prompt: "《赤壁赋》中，苏轼从变化的角度看，认为天地万物连一瞬间都不能保持不变的两句是“___，___”。",
                               answer: "盖将自其变者而观之，则天地曾不能以一瞬",
                               hint: "变者 / 一瞬"),
                ReciteQuestion(id: "chibifu-q4",
                               prompt: "《赤壁赋》中，苏轼认为江上清风与山间明月“___，___”，是造物者无穷无尽的宝藏。",
                               answer: "取之无禁，用之不竭",
                               hint: "无禁 / 不竭")
            ]
        ),
        RecitePassage(
            id: "niannujiao",
            title: "念奴娇·赤壁怀古",
            author: "苏轼",
            dynasty: "宋",
            category: "词",
            paragraphs: [
                "大江东去，浪淘尽，千古风流人物。故垒西边，人道是，三国周郎赤壁。乱石穿空，惊涛拍岸，卷起千堆雪。江山如画，一时多少豪杰。",
                "遥想公瑾当年，小乔初嫁了，雄姿英发。羽扇纶巾，谈笑间，樯橹灰飞烟灭。故国神游，多情应笑我，早生华发。人生如梦，一尊还酹江月。"
            ],
            guide: ReciteGuide(
                structure: "上阕写景怀古：大江 → 故垒 → 赤壁奇景 → 豪杰；下阕写人抒怀：周瑜 → 自己 → 人生如梦。",
                steps: [
                    "上阕按“大江东去 → 故垒西边 → 乱石穿空 → 江山如画”的镜头推进。",
                    "下阕先记周瑜“小乔初嫁”“羽扇纶巾”，再转到“多情应笑我”。",
                    "结尾“人生如梦，一尊还酹江月”单独成组，注意“酹”字。"
                ],
                errors: ["垒", "纶巾", "樯橹", "华发", "尊", "酹"]
            ),
            questions: [
                ReciteQuestion(id: "niannujiao-q1",
                               prompt: "《念奴娇·赤壁怀古》中，苏轼用“___，___，___”三句集中描写赤壁险要的形势。",
                               answer: "乱石穿空，惊涛拍岸，卷起千堆雪",
                               hint: "乱石 / 惊涛 / 千堆雪"),
                ReciteQuestion(id: "niannujiao-q2",
                               prompt: "《念奴娇·赤壁怀古》中，苏轼用“___，___，___”三句写周瑜的儒将风度与战功。",
                               answer: "羽扇纶巾，谈笑间，樯橹灰飞烟灭",
                               hint: "羽扇纶巾 / 谈笑 / 灰飞烟灭"),
                ReciteQuestion(id: "niannujiao-q3",
                               prompt: "《念奴娇·赤壁怀古》的结尾“___，___”两句，表达了苏轼旷达中的无奈。",
                               answer: "人生如梦，一尊还酹江月",
                               hint: "如梦 / 酹江月")
            ]
        ),
        RecitePassage(
            id: "yongyule",
            title: "永遇乐·京口北固亭怀古",
            author: "辛弃疾",
            dynasty: "宋",
            category: "词",
            paragraphs: [
                "千古江山，英雄无觅，孙仲谋处。舞榭歌台，风流总被，雨打风吹去。斜阳草树，寻常巷陌，人道寄奴曾住。想当年，金戈铁马，气吞万里如虎。",
                "元嘉草草，封狼居胥，赢得仓皇北顾。四十三年，望中犹记，烽火扬州路。可堪回首，佛狸祠下，一片神鸦社鼓。凭谁问：廉颇老矣，尚能饭否？"
            ],
            guide: ReciteGuide(
                structure: "上阕怀孙权、刘裕两位英雄；下阕借刘义隆草率北伐与廉颇典故，抒发壮志难酬。",
                steps: [
                    "上阕先记“千古江山，英雄无觅，孙仲谋处”，再转到“寄奴曾住”。",
                    "“金戈铁马，气吞万里如虎”是刘裕的定格句，单独背。",
                    "下阕按“元嘉草草 → 四十三年 → 佛狸祠 → 廉颇”的典故顺序串。",
                    "结尾问句要背出语气：“凭谁问：廉颇老矣，尚能饭否？”"
                ],
                errors: ["榭", "巷陌", "胥", "仓皇", "佛狸", "祠", "鸦", "社鼓", "廉颇"]
            ),
            questions: [
                ReciteQuestion(id: "yongyule-q1",
                               prompt: "《永遇乐·京口北固亭怀古》中，辛弃疾用“___，___”两句回忆刘裕当年北伐的雄姿。",
                               answer: "金戈铁马，气吞万里如虎",
                               hint: "金戈 / 气吞"),
                ReciteQuestion(id: "yongyule-q2",
                               prompt: "《永遇乐·京口北固亭怀古》中，辛弃疾用“___，___，___”三句写宋文帝草率北伐、结果惨败。",
                               answer: "元嘉草草，封狼居胥，赢得仓皇北顾",
                               hint: "元嘉 / 狼居胥 / 仓皇"),
                ReciteQuestion(id: "yongyule-q3",
                               prompt: "《永遇乐·京口北固亭怀古》的结尾用廉颇的典故，表达自己不被重用的愤懑：“凭谁问：___，___？”",
                               answer: "廉颇老矣，尚能饭否",
                               hint: "廉颇 / 饭否")
            ]
        ),
        RecitePassage(
            id: "duangexing",
            title: "短歌行",
            author: "曹操",
            dynasty: "汉",
            category: "诗",
            paragraphs: [
                "对酒当歌，人生几何！譬如朝露，去日苦多。慨当以慷，忧思难忘。何以解忧？唯有杜康。",
                "青青子衿，悠悠我心。但为君故，沉吟至今。呦呦鹿鸣，食野之苹。我有嘉宾，鼓瑟吹笙。",
                "明明如月，何时可掇？忧从中来，不可断绝。越陌度阡，枉用相存。契阔谈䜩，心念旧恩。",
                "月明星稀，乌鹊南飞。绕树三匝，何枝可依？山不厌高，海不厌深。周公吐哺，天下归心。"
            ],
            guide: ReciteGuide(
                structure: "四解：人生苦短（忧）→ 思慕贤才（青青子衿）→ 求贤不得（明明如月）→ 招纳贤才（周公吐哺）。",
                steps: [
                    "第一解抓“朝露”“杜康”两个意象，先背“何以解忧？唯有杜康”。",
                    "第二解连用《诗经》成句，按“子衿 → 鹿鸣 → 嘉宾”顺序背。",
                    "第三解记“明明如月”“越陌度阡”两组。",
                    "第四解以乌鹊南飞作比，落到“周公吐哺，天下归心”。"
                ],
                errors: ["衿", "呦", "苹", "瑟", "笙", "掇", "阡", "契阔", "䜩", "匝", "哺"]
            ),
            questions: [
                ReciteQuestion(id: "duangexing-q1",
                               prompt: "《短歌行》中，曹操用“___，___”两句比喻人生短暂。",
                               answer: "譬如朝露，去日苦多",
                               hint: "朝露 / 去日"),
                ReciteQuestion(id: "duangexing-q2",
                               prompt: "《短歌行》中，曹操引用《诗经》表达对贤才思慕的两句是“___，___”。",
                               answer: "青青子衿，悠悠我心",
                               hint: "子衿 / 我心"),
                ReciteQuestion(id: "duangexing-q3",
                               prompt: "《短歌行》中，曹操用“___，___”两句表明自己像周公一样礼贤下士、渴望天下归心。",
                               answer: "周公吐哺，天下归心",
                               hint: "周公 / 归心")
            ]
        ),
        RecitePassage(
            id: "denggao",
            title: "登高",
            author: "杜甫",
            dynasty: "唐",
            category: "诗",
            paragraphs: [
                "风急天高猿啸哀，渚清沙白鸟飞回。",
                "无边落木萧萧下，不尽长江滚滚来。",
                "万里悲秋常作客，百年多病独登台。",
                "艰难苦恨繁霜鬓，潦倒新停浊酒杯。"
            ],
            guide: ReciteGuide(
                structure: "前两联写景：风急天高 → 落木长江；后两联抒情：漂泊多病 → 艰难白头。",
                steps: [
                    "首联按“风、天、猿、渚、沙、鸟”六种景物背。",
                    "颔联抓“无边落木”与“不尽长江”的对仗。",
                    "颈联“万里悲秋”对“百年多病”，把时空两条线记住。",
                    "尾联落到“繁霜鬓”“浊酒杯”，注意“潦倒”的写法。"
                ],
                errors: ["啸", "渚", "萧", "鬓", "潦倒", "浊"]
            ),
            questions: [
                ReciteQuestion(id: "denggao-q1",
                               prompt: "《登高》中，杜甫用“___，___”两句描写秋天落叶和长江的壮阔景象。",
                               answer: "无边落木萧萧下，不尽长江滚滚来",
                               hint: "落木 / 长江"),
                ReciteQuestion(id: "denggao-q2",
                               prompt: "《登高》中，杜甫用“___，___”两句概括自己漂泊异乡、年老多病的处境。",
                               answer: "万里悲秋常作客，百年多病独登台",
                               hint: "万里 / 百年"),
                ReciteQuestion(id: "denggao-q3",
                               prompt: "《登高》中，杜甫用“___，___”两句写自己因艰难困苦而白发日多、因病戒酒。",
                               answer: "艰难苦恨繁霜鬓，潦倒新停浊酒杯",
                               hint: "霜鬓 / 浊酒")
            ]
        ),
        RecitePassage(
            id: "jinse",
            title: "锦瑟",
            author: "李商隐",
            dynasty: "唐",
            category: "诗",
            paragraphs: [
                "锦瑟无端五十弦，一弦一柱思华年。",
                "庄生晓梦迷蝴蝶，望帝春心托杜鹃。",
                "沧海月明珠有泪，蓝田日暖玉生烟。",
                "此情可待成追忆？只是当时已惘然。"
            ],
            guide: ReciteGuide(
                structure: "首联由锦瑟起兴；中间两联连用四个典故；尾联收束到追忆与惘然。",
                steps: [
                    "先记首联“五十弦”“思华年”。",
                    "中间两联按“庄生—望帝—沧海—蓝田”四个典故背。",
                    "尾联是问句，背出“可待……？只是……”的语气。"
                ],
                errors: ["弦", "柱", "蝴蝶", "杜鹃", "沧", "惘然"]
            ),
            questions: [
                ReciteQuestion(id: "jinse-q1",
                               prompt: "《锦瑟》中，李商隐用“___，___”两句借庄周梦蝶和望帝啼鹃的典故抒发情感。",
                               answer: "庄生晓梦迷蝴蝶，望帝春心托杜鹃",
                               hint: "庄生 / 望帝"),
                ReciteQuestion(id: "jinse-q2",
                               prompt: "《锦瑟》中，李商隐用“___，___”两句写沧海月明、蓝田日暖的朦胧意境。",
                               answer: "沧海月明珠有泪，蓝田日暖玉生烟",
                               hint: "沧海 / 蓝田"),
                ReciteQuestion(id: "jinse-q3",
                               prompt: "《锦瑟》的尾联“___，___”两句，表达了对往事的追忆与惘然。",
                               answer: "此情可待成追忆？只是当时已惘然",
                               hint: "追忆 / 惘然")
            ]
        ),
        RecitePassage(
            id: "yumeiren",
            title: "虞美人",
            author: "李煜",
            dynasty: "南唐",
            category: "词",
            paragraphs: [
                "春花秋月何时了？往事知多少。小楼昨夜又东风，故国不堪回首月明中。",
                "雕栏玉砌应犹在，只是朱颜改。问君能有几多愁？恰似一江春水向东流。"
            ],
            guide: ReciteGuide(
                structure: "上阕由春花秋月引出故国之思；下阕由物是人非落到“一江春水”的愁。",
                steps: [
                    "上阕先记问句“春花秋月何时了？往事知多少”。",
                    "“小楼昨夜又东风，故国不堪回首月明中”连成一组背。",
                    "下阕抓“雕栏玉砌应犹在，只是朱颜改”的对比。",
                    "结尾设问自答，背出“恰似一江春水向东流”。"
                ],
                errors: ["砌", "犹", "堪", "愁"]
            ),
            questions: [
                ReciteQuestion(id: "yumeiren-q1",
                               prompt: "《虞美人》中，李煜用“___，___”两句直接抒发对故国的无尽愁思。",
                               answer: "问君能有几多愁？恰似一江春水向东流",
                               hint: "几多愁 / 一江春水"),
                ReciteQuestion(id: "yumeiren-q2",
                               prompt: "《虞美人》中，李煜用“___，___”两句写物是人非的感慨。",
                               answer: "雕栏玉砌应犹在，只是朱颜改",
                               hint: "雕栏 / 朱颜"),
                ReciteQuestion(id: "yumeiren-q3",
                               prompt: "《虞美人》中，李煜用“___，___”两句写东风又起、月明之夜不堪回首故国。",
                               answer: "小楼昨夜又东风，故国不堪回首月明中",
                               hint: "东风 / 月明")
            ]
        ),
        RecitePassage(
            id: "shengshengman",
            title: "声声慢",
            author: "李清照",
            dynasty: "宋",
            category: "词",
            paragraphs: [
                "寻寻觅觅，冷冷清清，凄凄惨惨戚戚。乍暖还寒时候，最难将息。三杯两盏淡酒，怎敌他、晚来风急！雁过也，正伤心，却是旧时相识。",
                "满地黄花堆积，憔悴损，如今有谁堪摘？守着窗儿，独自怎生得黑！梧桐更兼细雨，到黄昏、点点滴滴。这次第，怎一个愁字了得！"
            ],
            guide: ReciteGuide(
                structure: "上阕由叠字起笔，写乍暖还寒、淡酒、过雁；下阕写黄花、守窗、梧桐细雨，最后以“愁”收束。",
                steps: [
                    "开篇十四个叠字按“寻觅—冷清—凄惨戚戚”三组背。",
                    "上阕抓“乍暖还寒”“三杯两盏”“雁过也”三个层次。",
                    "下阕按“黄花 → 守窗 → 梧桐细雨”推进。",
                    "结尾“这次第，怎一个愁字了得”单独背。"
                ],
                errors: ["戚", "乍", "将息", "憔悴", "堪摘", "梧桐", "次第"]
            ),
            questions: [
                ReciteQuestion(id: "shengshengman-q1",
                               prompt: "《声声慢》开篇用“___，___，___”十四个叠字，奠定全词凄凉基调。",
                               answer: "寻寻觅觅，冷冷清清，凄凄惨惨戚戚",
                               hint: "寻觅 / 冷清 / 凄惨戚戚"),
                ReciteQuestion(id: "shengshengman-q2",
                               prompt: "《声声慢》中，李清照用“___，___”两句写黄昏细雨打在梧桐上的凄凉。",
                               answer: "梧桐更兼细雨，到黄昏、点点滴滴",
                               hint: "梧桐 / 细雨 / 黄昏"),
                ReciteQuestion(id: "shengshengman-q3",
                               prompt: "《声声慢》的结尾用“___，___”两句直抒愁情、收束全词。",
                               answer: "这次第，怎一个愁字了得",
                               hint: "次第 / 愁字")
            ]
        ),
        RecitePassage(
            id: "meng",
            title: "氓",
            author: "《诗经·卫风》",
            dynasty: "先秦",
            category: "诗",
            paragraphs: [
                "氓之蚩蚩，抱布贸丝。匪来贸丝，来即我谋。送子涉淇，至于顿丘。匪我愆期，子无良媒。将子无怒，秋以为期。",
                "乘彼垝垣，以望复关。不见复关，泣涕涟涟。既见复关，载笑载言。尔卜尔筮，体无咎言。以尔车来，以我贿迁。",
                "桑之未落，其叶沃若。于嗟鸠兮，无食桑葚！于嗟女兮，无与士耽！士之耽兮，犹可说也。女之耽兮，不可说也。",
                "桑之落矣，其黄而陨。自我徂尔，三岁食贫。淇水汤汤，渐车帷裳。女也不爽，士贰其行。士也罔极，二三其德。",
                "三岁为妇，靡室劳矣。夙兴夜寐，靡有朝矣。言既遂矣，至于暴矣。兄弟不知，咥其笑矣。静言思之，躬自悼矣。",
                "及尔偕老，老使我怨。淇则有岸，隰则有泮。总角之宴，言笑晏晏。信誓旦旦，不思其反。反是不思，亦已焉哉！"
            ],
            guide: ReciteGuide(
                structure: "六章叙事：恋爱订婚 → 迎娶 → 劝诫女子 → 婚后被弃 → 自伤 → 决绝。",
                steps: [
                    "第一章抓“氓之蚩蚩 → 送子涉淇 → 秋以为期”的求婚过程。",
                    "第二章记“乘彼垝垣”“泣涕涟涟”“载笑载言”的动作变化。",
                    "第三、四章以桑叶起兴，先“沃若”后“黄而陨”，对应感情由盛转衰。",
                    "第五章写婚后操劳与遭受暴力，第六章以“亦已焉哉”收束。"
                ],
                errors: ["蚩", "匪", "愆", "垝垣", "涟", "筮", "贿", "葚", "耽", "陨", "徂", "汤汤", "渐", "帷裳", "罔极", "靡", "夙", "咥", "隰", "泮", "晏"]
            ),
            questions: [
                ReciteQuestion(id: "meng-q1",
                               prompt: "《氓》中，女子回忆自己送男子渡过淇水、直到顿丘的两句是“___，___”。",
                               answer: "送子涉淇，至于顿丘",
                               hint: "涉淇 / 顿丘"),
                ReciteQuestion(id: "meng-q2",
                               prompt: "《氓》中，女子以斑鸠作比，告诫女子不要沉溺于爱情的句子是“于嗟鸠兮，无食桑葚！___，___”。",
                               answer: "于嗟女兮，无与士耽",
                               hint: "女兮 / 士耽"),
                ReciteQuestion(id: "meng-q3",
                               prompt: "《氓》的结尾，女子用“___，___”两句表示对负心男子的决绝。",
                               answer: "反是不思，亦已焉哉",
                               hint: "反是 / 已焉哉")
            ]
        ),
        RecitePassage(
            id: "guiyuantianju",
            title: "归园田居（其一）",
            author: "陶渊明",
            dynasty: "东晋",
            category: "诗",
            paragraphs: [
                "少无适俗韵，性本爱丘山。误落尘网中，一去三十年。",
                "羁鸟恋旧林，池鱼思故渊。开荒南野际，守拙归园田。",
                "方宅十余亩，草屋八九间。榆柳荫后檐，桃李罗堂前。",
                "暧暧远人村，依依墟里烟。狗吠深巷中，鸡鸣桑树颠。",
                "户庭无尘杂，虚室有余闲。久在樊笼里，复得返自然。"
            ],
            guide: ReciteGuide(
                structure: "三层：本性爱田园 → 归田后的居所与村景 → 摆脱樊笼的舒畅。",
                steps: [
                    "先记“少无适俗韵，性本爱丘山”与“羁鸟恋旧林，池鱼思故渊”两组。",
                    "中间写景按“方宅—草屋—榆柳—桃李”的空间顺序背。",
                    "村景抓“暧暧远人村，依依墟里烟”和“狗吠”“鸡鸣”的动静对照。",
                    "结尾“久在樊笼里，复得返自然”点题。"
                ],
                errors: ["韵", "羁", "拙", "荫", "暧", "墟", "颠", "樊笼"]
            ),
            questions: [
                ReciteQuestion(id: "guiyuantianju-q1",
                               prompt: "《归园田居（其一）》中，陶渊明用“___，___”两句比喻自己被官场束缚、思念田园。",
                               answer: "羁鸟恋旧林，池鱼思故渊",
                               hint: "羁鸟 / 池鱼"),
                ReciteQuestion(id: "guiyuantianju-q2",
                               prompt: "《归园田居（其一）》中，陶渊明用“___，___”两句描写远处村落和炊烟的朦胧景象。",
                               answer: "暧暧远人村，依依墟里烟",
                               hint: "暧暧 / 依依"),
                ReciteQuestion(id: "guiyuantianju-q3",
                               prompt: "《归园田居（其一）》的结尾“___，___”两句，表达了回归自然的喜悦。",
                               answer: "久在樊笼里，复得返自然",
                               hint: "樊笼 / 返自然")
            ]
        )
    ]

    private static var cachedPassages: [RecitePassage]?
    private static var cachedByID: [String: RecitePassage]?

    /// 三层合并后的篇库：内置 12 篇 → 安装包 JSON → 服务端热更新。
    static var passages: [RecitePassage] {
        if let cachedPassages { return cachedPassages }
        let merged = mergePassages()
        cachedPassages = merged
        return merged
    }

    static var byID: [String: RecitePassage] {
        if let cachedByID { return cachedByID }
        let map = Dictionary(passages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        cachedByID = map
        return map
    }

    static func passage(_ id: String) -> RecitePassage? { byID[id] }

    /// 内容热更新落盘后调用，下次读取时重新合并。
    static func invalidateContentCache() {
        cachedPassages = nil
        cachedByID = nil
    }

    // MARK: - 数据加载

    private struct Dataset: Decodable {
        let items: [RecitePassage]
    }

    private static func mergePassages() -> [RecitePassage] {
        let remote = decode(ContentCache.shared.data(for: "recite.passages"))
        let bundled = decode(bundleData())
        let overlay = remote.isEmpty ? bundled : remote
        guard !overlay.isEmpty else { return builtins }

        var pending: [String: RecitePassage] = [:]
        for passage in overlay { pending[passage.id] = passage }

        var result = builtins
        for index in result.indices {
            if let replacement = pending.removeValue(forKey: result[index].id) {
                result[index] = replacement
            }
        }
        // 新增篇目按 JSON 里的顺序追加，保证每日轮换稳定。
        for passage in overlay where pending[passage.id] != nil {
            result.append(passage)
        }
        return result
    }

    private static func bundleData() -> Data? {
        let url = Bundle.main.url(forResource: "passages", withExtension: "json", subdirectory: "Recite")
            ?? Bundle.main.url(forResource: "passages", withExtension: "json")
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func decode(_ data: Data?) -> [RecitePassage] {
        guard let data,
              let payload = try? JSONDecoder().decode(Dataset.self, from: data) else { return [] }
        return payload.items
    }
}
