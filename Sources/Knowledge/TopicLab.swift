import Foundation

enum TopicLibrary {
    static let all: [TopicLabItem] = {
        guard let url = Bundle.main.url(forResource:"topic-lab",withExtension:"json",subdirectory:"StudyFlow"),
              let data = try? Data(contentsOf:url),
              let cards = try? JSONDecoder().decode([TopicLabItem].self,from:data),
              Set(cards.map(\.id)).count == cards.count,
              cards.allSatisfy({ $0.steps.count == 3 && $0.questions.count == 3 && $0.questions.allSatisfy { $0.options.count == 2 && $0.options.indices.contains($0.answer) } })
        else { return [] }
        return cards
    }()
}

@MainActor
enum TopicLab {
    static let history = "study.topic.practice.v1"
    static let paperKey = "study.topic.return.v1"
    static let bagKey = "study.topic.bag.v1"
    static let wristKey = "study.topic.flash.v1"

    static func read<T:Decodable>(_ kind:T.Type, _ value:Any?) -> T? {
        guard let value,JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject:value) else { return nil }
        return try? JSONDecoder().decode(kind,from:data)
    }

    static func prepare(_ store:LocalStore, cards:[TopicLabItem] = TopicLibrary.all) -> [TopicFocus] {
        let date=ExamSprintCatalog.todayDayKey()
        let history=read([String:TopicTrace].self,store.rawValue(forKey:Self.history)) ?? [:]
        let knowledge=read(KnowledgeMasteryPayload.self,store.rawValue(forKey: KnowledgeStore.masteryKey))?.map ?? [:]
        let rows=ExamMistakeStore.records(from:store).filter { !$0.mastered }
        let sessions=ExamReviewV3Store.shared.sessions.filter { $0.ownerSpace == store.spaceID }
        let prefix="todayos.examsprint.ios."+store.spaceFileToken+"."
        var retries=[SprintMistakeItem]()
        if let raw=UserDefaults.standard.data(forKey:prefix+"mistakes") {
            retries=(try? JSONDecoder().decode([SprintMistakeItem].self,from:raw)) ?? []
        }
        let phase=Set(ExamSprintCatalog.currentPhase().topics.map(\.id))
        var lead=[String:Int]()
        for (subject,day) in ExamSprintCatalog.defaultExamDates {
            lead[subject]=ExamSprintCatalog.daysBetween(date,day)
        }
        var evidence=[String:[(String,String,Bool)]]()
        for row in rows {
            let text=row.point.isEmpty ? String(row.stem.prefix(110)) : row.point
            evidence[row.subject, default:[]].append((text,row.reasonTag.isEmpty ? row.reason : row.reasonTag,row.nextReview <= date))
        }
        for row in retries where row.state != "DELAYED_REVIEW_PASSED" {
            evidence[row.subject,default:[]].append((row.topic,row.cause,row.nextReview<=date))
        }
        for session in sessions {
            for q in session.entries where q.mastery != .spacedMastered && !q.knowledgeTag.isEmpty {
                evidence[session.subject,default:[]].append((q.knowledgeTag,q.reasons.first?.rawValue ?? q.outcome.label,false))
            }
        }
        let result=cards.map { item -> TopicFocus in
            let matched=(evidence[item.subject] ?? []).filter { item.matches($0.0) }
            let causes=matched.map { String($0.1.prefix(16)) }.filter { !$0.isEmpty }
            let grouped=Dictionary(grouping:causes,by:{$0})
            let main=grouped.keys.sorted { a,b in
                let x=grouped[a]?.count ?? 0,y=grouped[b]?.count ?? 0
                return x==y ? a<b : x>y
            }.first
            let trace=history[item.id]
            let age=trace.flatMap { ExamSprintCatalog.daysBetween($0.date,date) } ?? 0
            let prior=TopicDecision.prior(knowledge[item.key]?.v)
            return TopicDecision.rank(item,trace:trace,base:prior,errors:matched.count,
                                      overdue:matched.filter { $0.2 }.count,cause:main,gap:lead[item.subject],
                                      age:age,phase:phase.contains(item.sprint))
        }
        return TopicDecision.priority(result)
    }

    static func record(_ focus:TopicFocus, answers:[Int], owner:String, in store:LocalStore) throws -> TopicTrace {
        guard owner==store.spaceID else { throw LocalStore.StudyChangeError.stale }
        let raw=store.rawValue(forKey:history)
        guard let all=read([String:TopicTrace].self,raw) ?? (raw == nil ? [:] : nil),
              let value=TopicDecision.trace(focus.card,answers:answers,day:ExamSprintCatalog.todayDayKey(),
                                          previous:all[focus.id],base:focus.mastery) else { throw LocalStore.StudyChangeError.invalid }
        let encoded=try JSONSerialization.jsonObject(with:JSONEncoder().encode(value))
        _ = try store.commitStudyEdit(owner:owner,version:store.dataVersion,keys:[history]) { data in
            var current=data[history] as? [String:Any] ?? [:]
            current[focus.id]=encoded
            data[history]=current
        }
        return value
    }

    static func plan(_ card:TopicLabItem, in store:LocalStore, tomorrow:Bool=false) -> String {
        let date=Calendar.current.date(byAdding:.day,value:tomorrow ? 1:0,to:Date()) ?? Date()
        let label=card.subject+" · "+card.title+" · 三题复测"
        if store.todayTasks(on:date).contains(where:{$0.name == label}) { return "这项已在计划中" }
        let result=store.addTask(date:TaskDate.taskKey(for:date),slot:"晚上",name:label,type:"考点复习",
                                 subject:card.subject,minutes:12,floor:"先做第一题，订正一个易错点",reminderEnabled:false)
        return result ? (tomorrow ? "已加入明日计划" : "已加入今日计划") : "未保存，请先检查计划页"
    }

    static func schoolDate(_ now:Date=Date()) -> String {
        let calendar=Calendar.current
        let n=calendar.component(.hour,from:now)*60+calendar.component(.minute,from:now)
        let d=calendar.date(byAdding:.day,value:n < 395 ? 0 : 1,to:now) ?? now
        return WristEvent.dayKey(d)
    }
    static func lines(_ store:LocalStore,key:String,date:String)->[String] {
        let saved=store.rawValue(forKey:key) as? [String:[String]]
        return saved?[date] ?? []
    }
    static func queue(_ text:String, key:String, in store:LocalStore) -> String {
        let day=schoolDate()
        let value=String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(68))
        guard !value.isEmpty else { return "先写下要带的内容" }
        do {
            _ = try store.commitStudyEdit(owner:store.spaceID,version:store.dataVersion,keys:[key]) { data in
                guard data[key] == nil || data[key] is [String:[String]] else { throw LocalStore.StudyChangeError.invalid }
                var list=data[key] as? [String:[String]] ?? [:]
                var current=list[day] ?? []
                if !current.contains(value) {
                    if key == paperKey && current.count>=6 { throw LocalStore.StudyChangeError.invalid }
                    current.append(value)
                }
                list[day]=current
                data[key]=list
            }
            return "已加入 "+day+" "+(key == paperKey ? "返校 A4" : "书包清单")
        } catch { return key == paperKey ? "未写入，请检查返校单是否已满 6 项" : "未保存，请到书包页检查" }
    }
    static func send(_ item:TopicLabItem, in store:LocalStore) async -> String {
        let link=WristLink.shared
        link.activate(store)
        guard link.paired else { return "请先在设置里配对手表" }
        guard !link.busy else { return "正在同步，稍后重试" }
        let owner=store.spaceID
        let data:[String:Any]=["id":"topic."+item.id,"level":1,"title":item.title,
                               "text":String((item.principle+" · "+item.trap).prefix(175)),
                               "at":Int(Date().timeIntervalSince1970*1000),"read":false]
        do {
            _ = try store.commitStudyEdit(owner:owner,version:store.dataVersion,keys:[wristKey]) { raw in
                raw[wristKey]=data
            }
        } catch { return "速记卡没有保存，请重试" }
        await link.run("sync",store:store)
        return owner == store.spaceID ? link.status : ""
    }
}
