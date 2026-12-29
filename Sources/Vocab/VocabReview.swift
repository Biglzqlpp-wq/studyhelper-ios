import SwiftUI
import CryptoKit

struct VocabReviewWord: Decodable, Identifiable {
    let no:Int
    let word:String
    let cn:String
    let blank:String
    var id:Int {no}
    var front:String {blank=="en" ? word : cn}
    var answer:String {blank=="en" ? cn : word}
    var row:[String:Any] { ["no":no,"word":word,"cn":cn,"blank":blank] }
}

@MainActor
enum VocabReview {
    struct Parsed:Decodable {let nos:[Int];let invalid:Bool}
    struct Morning:Decodable {let time:String}
    static func parse(_ raw:String,count:Int) -> Parsed {
        (try? StudyRuntime.shared.run("quizNumbers",["input":raw,"maxNo":count],as:Parsed.self)) ?? Parsed(nos:[],invalid:true)
    }
    static func digest(_ s:String)->String {
        SHA256.hash(data:Data(s.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func time(_ store:LocalStore, day:String) throws -> String {
        let tasks=store.allTasks().map { task -> [String:Any] in
            let parts:[[String:Any]]=task.studySegments.map { ["date":$0.date,"start":$0.start,"end":$0.end] }
            let matches=TaskDate.dayFormatter.date(from:day).map{task.matchesDay($0)} ?? false
            return ["date":matches ? day : (task.fullDate ?? task.date),"minutes":task.plannedMinutes ?? 25,"time":task.time ?? "","segments":parts]
        }
        let input:[String:Any]=["date":day,"tasks":tasks,"routine":try QuickWeekEngine.savedRoutine(store.spaceFileToken)]
        return try StudyRuntime.shared.run("reviewTime",input,as:Morning.self).time
    }
    static func schedule(_ store:LocalStore,owner:String,title:String,words:[VocabReviewWord]) throws -> String {
        guard store.spaceID==owner, !words.isEmpty, words.count<=150 else {throw LocalStore.StudyChangeError.stale}
        let now=Date(),today=TaskDate.dayKey(for:now)
        guard let next=Calendar.current.date(byAdding:.day,value:1,to:now) else {throw LocalStore.StudyChangeError.invalid}
        let day=TaskDate.dayKey(for:next)
        let batch=digest("vocab-1\n"+day+"\n"+words.map{"\($0.no)\t\($0.word)\t\($0.cn)\t\($0.blank)"}.joined(separator:"\n"))
        guard let uuid=UUID(uuidString:[0,8,12,16,20].enumerated().map { pair -> String in
            let sizes=[8,4,4,4,12]
            return String(batch.dropFirst(pair.element).prefix(sizes[pair.offset]))
        }.joined(separator:"-")) else { throw LocalStore.StudyChangeError.invalid }
        let id=uuid.uuidString
        let date=Calendar.current.isDate(now,equalTo:next,toGranularity:.year) ? TaskDate.taskKey(for:next) : day
        let at=try time(store,day:day)
        let name="英语早读 · \(words.count) 个错词二刷"
        let existing=store.allTasks().filter{$0.matchesDay(next) && $0.slot=="上午"}
        var label=name, index=2
        while existing.contains(where:{$0.name==label}) {label=name+"（\(index)）";index+=1}
        try store.commitStudyEdit(owner:owner,version:store.dataVersion,keys:["计划","错题本"]) { data in
            guard data["计划"] == nil || data["计划"] is [String:Any],
                  data["错题本"] == nil || data["错题本"] is [[String:Any]] else {throw LocalStore.StudyChangeError.invalid}
            var plan=data["计划"] as? [String:Any] ?? [:]
            guard plan["任务"] == nil || plan["任务"] is [[String:Any]] else {throw LocalStore.StudyChangeError.invalid}
            var tasks=plan["任务"] as? [[String:Any]] ?? []
            if tasks.contains(where:{ $0["vocabBatch"] as? String == batch }){
                throw StudyRuntime.Failure("这组错词已安排，可在计划中打开复练。")
            }
            guard !at.isEmpty else { throw StudyRuntime.Failure("明早没有连续的 10 分钟，请核对作息或调整计划。") }
            let entry:[String:Any]=["日期":date,"fullDate":day,"时段":"上午","名称":label,"时间":at,"类型":"错词复练",
                "subject":"英语","subjectLocked":true,"预计分钟":10,"提醒":true,"保底":"合上答案，按原题号反向默写。",
                "vocabBatch":batch,"vocabTitle":title,"vocabItems":words.map(\.row),"id":id,"taskId":id,"legacyRefs":[date+"|上午|"+label]]
            tasks.append(entry)
            plan["任务"]=tasks
            data["计划"]=plan
            var errors=data["错题本"] as? [[String:Any]] ?? []
            var lookup:[String:Int]=[:]
            for (i,row) in errors.enumerated() where row["from"] as? String == "vocab-v1" {
                if let key=row["id"] as? String,lookup[key]==nil {lookup[key]=i}
            }
            var seen=Set<String>()
            for w in words {
                let mid="vocab-"+digest(w.word+"\t"+w.cn)
                guard seen.insert(mid).inserted else {continue}
                let i=lookup[mid] ?? errors.count
                if i==errors.count {
                    errors.append(["id":mid,"date":today,"subject":"英语","from":"vocab-v1","point":w.word,
                                   "reason":"默写 · "+title,"word":w.word,"cn":w.cn,"createdAt":TaskDate.stampFormatter.string(from:now)])
                }
                let fields:[String:Any]=["lastMissed":today,"status":"未解决","nextReview":day,"vocabBatch":batch,
                                         "no":w.no,"blank":w.blank,"stem":w.front,"answer":w.answer]
                errors[i].merge(fields){_,v in v}
            }
            data["错题本"]=errors
        }
        return "已加入错题本 · 明早 \(at) 按原题号二刷 \(words.count) 词。"
    }
    static func words(_ task:PlanTask,store:LocalStore)->[VocabReviewWord] {
        guard let batch=task.vocabBatch,let plan=store.rawValue(forKey:"计划") as? [String:Any],
              let tasks=plan["任务"] as? [[String:Any]],
              let row=tasks.first(where:{$0["vocabBatch"] as? String==batch}),
              let rows=row["vocabItems"] as? [[String:Any]],rows.count<=150,
              let data=try? JSONSerialization.data(withJSONObject:rows) else {return []}
        return (try? JSONDecoder().decode([VocabReviewWord].self,from:data)) ?? []
    }
}

struct VocabDrillPage:View {
    @EnvironmentObject private var store:LocalStore
    let task:PlanTask
    let owner:String
    @State private var index=0
    @State private var showAnswer=false
    var body:some View {
        let words=VocabReview.words(task,store:store)
        LSPage(no:"15D",en:"RECALL",title:"错词反向默写",sideTop:"\(words.count)",sideBottom:"词") {
            if owner != store.spaceID || words.isEmpty {
                Text("请回到计划，重新打开当前账号的复练。")
            } else if words.indices.contains(index) {
                let word=words[index]
                ProgressView(value:Double(index+(showAnswer ? 1:0)),total:Double(words.count)).tint(DS.Palette.brass)
                Text("\(index+1) / \(words.count) · 原卷第 \(word.no) 题").foregroundStyle(DS.Palette.text3)
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.airy) {
                        Text(word.front).font(.title2.bold()).foregroundStyle(DS.Palette.text1)
                        Text(showAnswer ? word.answer : "写在纸上，再核对答案。").foregroundStyle(DS.Palette.brass)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
                Button(showAnswer ? (index+1==words.count ? "结束本轮" : "下一词") : "核对答案") {
                    if showAnswer {index+=1}
                    showAnswer.toggle()
                }.buttonStyle(LSButtonStyle(kind:.ghost))
                if task.matchesDay(Date()) && store.status(for:task.id) != "done" {
                    NavigationLink { TimerPage(initialTaskID:task.id) } label: {
                        Label("打开这项任务的计时器",systemImage:"timer")
                    }.buttonStyle(LSButtonStyle(kind:.ghost))
                }
            } else {
                Text("本轮已核对，计时与任务完成请在计划中确认。").foregroundStyle(DS.Palette.text2)
                Button("再练一遍"){index=0;showAnswer=false}.buttonStyle(LSButtonStyle(kind:.ghost))
            }
        }
    }
}

struct VocabMistakeList:View {
    @EnvironmentObject private var store:LocalStore
    @State private var expanded=false
    var body:some View {
        let rows=(store.rawValue(forKey:"错题本") as? [[String:Any]] ?? []).filter { $0["from"] as? String == "vocab-v1" }
            .sorted { ($0["lastMissed"] as? String ?? "") > ($1["lastMissed"] as? String ?? "") }
        if !rows.isEmpty {
            DisclosureGroup("英语默写错词 · \(rows.count)",isExpanded:$expanded) {
                LazyVStack(alignment:.leading,spacing:DS.Spacing.sm) {
                    ForEach(rows.indices,id:\.self) { i in
                        let row=rows[i]
                        VStack(alignment:.leading,spacing:DS.Spacing.xxs) {
                            Text((row["word"] as? String ?? "")+"　"+(row["cn"] as? String ?? "")).foregroundStyle(DS.Palette.text1)
                            Text((row["reason"] as? String ?? "")+" · "+(row["nextReview"] as? String ?? "")).font(.caption).foregroundStyle(DS.Palette.text3)
                        }
                        Divider()
                    }
                }
            }.tint(DS.Palette.brass).foregroundStyle(DS.Palette.brass)
        }
    }
}
