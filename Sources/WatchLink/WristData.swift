import Foundation

// No account archive is made available to the watch. Only today's short projection is sealed.
@MainActor
enum WristData {
    static let received = Notification.Name("TodayOS.WristReceived")
    static let willImportDiary = Notification.Name("TodayOS.WristWillImportDiary")
    private static func prefix(_ store: LocalStore) -> String { "todayos.examsprint.ios." + store.spaceFileToken + "." }
    private static func mistakes(_ store: LocalStore) throws -> [SprintMistakeItem] {
        guard let raw = UserDefaults.standard.data(forKey:prefix(store)+"mistakes") else { return [] }
        return try JSONDecoder().decode([SprintMistakeItem].self,from:raw)
    }
    private static func stage(_ row:SprintMistakeItem) -> String {
        row.state == "VARIANT_PASSED" ? "D7" : row.state == "INDEPENDENT_RETRY" ? "D3" : "D1"
    }
    static func snapshot(_ store:LocalStore) throws -> Data {
        let now=Date(),day=WristEvent.dayKey(now),cal=Calendar(identifier:.gregorian)
        let tasks:[[String:Any]]=store.todayTasks().map { t -> [String:Any] in
            ["id":"plan:"+t.stableId,"title":t.name,"minutes":t.plannedMinutes ?? 0,
             "done":t.markedComplete || store.status(for:t.id)=="done"]
        }
        let focus=tasks.filter { $0["done"] as? Bool == false } + tasks.filter { $0["done"] as? Bool == true }
        let retry=try mistakes(store).filter{$0.state != "DELAYED_REVIEW_PASSED" && $0.nextReview<=day}
            .sorted{$0.nextReview<$1.nextReview}.prefix(28).map { m in
                ["id":m.id,"title":String((m.subject+" · "+m.topic).prefix(68)),"tip":String(m.cause.prefix(88)),
                 "due":m.nextReview.isEmpty ? day:m.nextReview,"stage":stage(m)]
            }
        let events=CalendarData.load(store).filter {cal.isDate($0.start,inSameDayAs:now)}.sorted{$0.start<$1.start}
        func minute(_ t:Date)->Int { cal.component(.hour,from:t)*60+cal.component(.minute,from:t) }
        let schedule:[[String:Any]]=events.compactMap { e in
            guard !e.allDay,e.kind=="course",let end=e.end,minute(end)>minute(e.start) else {return nil}
            return ["title":String(e.title.prefix(28)),"start":minute(e.start),"end":minute(end),"dismiss":e.title.contains("放学")]
        }
        let relay=DeviceRelay.shared
        let inbox=relay.ownsInbox(for:store.spaceID) ? relay.data : RelayInbox()
        var messages:[[String:Any]]=inbox.inbox.prefix(14).map { m in
            ["id":m.id,"level":m.level,"title":m.title,"text":String(m.body.prefix(180)),"read":inbox.box.seen[m.id] != nil,"at":m.at]
        }
        if let card = store.rawValue(forKey: TopicLab.wristKey) as? [String:Any],
           let title = card["title"] as? String,let text = card["text"] as? String,
           let at = card["at"] as? Int,let id = card["id"] as? String,id.hasPrefix("topic."),
           (0..<86_400_000).contains(Int(now.timeIntervalSince1970 * 1000) - at) {
            messages.insert(["id":id,"level":1,"title":String(title.prefix(45)),"text":String(text.prefix(175)),"read":false,"at":at], at:0)
        }
        var output:[String:Any] = ["v":1,"day":day,"tasks":Array(focus.prefix(4)),"retry":retry,
            "messages":Array(messages.prefix(14)),"schedule":Array(schedule.prefix(16)),
            "events":events.filter{$0.allDay || $0.kind != "course"}.prefix(12).map{String($0.title.prefix(60))}]
        if let exam=ExamSprintCatalog.defaultExamDates.filter({$0.value>=day}).min(by:{$0.value<$1.value}) {
            output["exam"]=["name":exam.key,"day":exam.value]
        }
        let ledger=PersonalLedgerSummaryStore.shared
        if let cents=ledger.wristCampus(owner:store.spaceID) {
            let weekday=(cal.component(.weekday,from:now)+5)%7
            output["budget"]=["days":max(0,5-weekday),"cents":cents]
        }
        return try JSONSerialization.data(withJSONObject:output,options:[.sortedKeys])
    }

    static func apply(_ x:WristEvent,_ store:LocalStore) throws -> Bool {
        let owner=store.spaceID, defaults=UserDefaults.standard, ns="wrist5."+store.spaceFileToken+"."
        guard let date=DiaryBook.date(x.day) else {return false}
        switch x.type {
        case "note":
            guard let uuid=WristEvent.uuid(x.id),let text=x.text else{return false}
            let memos=MemoStore.shared
            memos.activate(store)
            var n=StudyMemo(); n.text=text;n.id="memo."+uuid;n.createdAt=min(n.createdAt,x.at)
            if memos.book.list.contains(where:{$0.id==n.id}) {return true}
            return memos.save(n,in:store) != nil
        case "spend":return PersonalLedgerSummaryStore.shared.wristAdd(x,owner:owner)
        case "read":
            let relay=DeviceRelay.shared
            guard relay.ownsInbox(for:owner),let ref=x.ref else{return false}
            if relay.data.inbox.contains(where:{$0.id==ref}) && relay.data.box.seen[ref]==nil {
                relay.read(ref)
                return relay.data.box.seen[ref] != nil
            }
            return true
        case "done":
            let hits=store.todayTasks(on:date).filter{"plan:"+$0.stableId==x.task}
            guard hits.count==1,let t=hits.first else {return false}
            let timer=store.timer(for:t.id)
            if t.markedComplete || timer.status=="done" {return true}
            guard !timer.isRunning else {return false}
            return store.finishTask(t,status:"done",elapsedMs:timer.elapsedMs(now:Date()),from:"watch-check")
        case "focus":
            guard let end=x.finish,let m=x.minutes,!x.split.isEmpty else {return false}
            let stamp=DateFormatter();stamp.locale=Locale(identifier:"en_US_POSIX");stamp.dateFormat="yyyy/MM/dd HH:mm:ss"
            let id="watch."+x.id,finished=Date(timeIntervalSince1970:Double(end-1)/1000)
            _ = try store.commitStudyEdit(owner:owner,version:store.dataVersion,keys:["完成记录"]) { root in
                guard root["完成记录"]==nil || root["完成记录"] is [[String:Any]] else {throw LocalStore.StudyChangeError.invalid}
                var rows=root["完成记录"] as? [[String:Any]] ?? []
                if rows.contains(where:{$0["recordId"] as? String==id}){return}
                rows.append(["recordId":id,"task":"手表专注","date":String(x.day.suffix(5)).replacingOccurrences(of:"-",with:"."),
                    "slot":"手表","type":"自主学习","status":"已完成","from":"watch-focus","subject":"其他","completedAt":stamp.string(from:finished),
                    "minutes":m,"focusTotalMs":m*60000,"focusDayMs":x.split])
                root["完成记录"]=rows
            }
            return true
        case "mood":
            guard let mood=x.mood,let energy=x.energy else{return false}
            NotificationCenter.default.post(name:willImportDiary,object:owner)
            var book=DiaryBook(spaceID:owner)
            guard !book.readOnly else{return false}
            var entry=book.entries[x.day] ?? DiaryDay()
            if !entry.moods.contains(mood){entry.moods.append(mood)}
            if entry.energy==nil {entry.energy=energy*2}
            book.update(entry,day:x.day);book.persist()
            guard book.error==nil else{return false}
            NotificationCenter.default.post(name:received,object:owner)
            return true
        case "water":
            guard CampusWater.record(x.id,key:CampusWater.key(store.spaceFileToken,x.day),in:defaults) else { return false }
            NotificationCenter.default.post(name:received,object:owner)
            return true
        case "retry":
            var list=try mistakes(store)
            guard let next=x.transition,let ref=x.ref,let expected=x.stage else{return false}
            // The phone may already have removed the card or moved it to a later review.
            guard let i=list.firstIndex(where:{$0.id==ref}) else{return true}
            let card=list[i]
            guard card.state != "DELAYED_REVIEW_PASSED",card.nextReview<=x.day,stage(card)==expected else{return true}
            guard let planned=Calendar(identifier:.gregorian).date(byAdding:.day,value:next.days,to:date) else{return false}
            list[i].state=next.state
            list[i].nextReview=next.days==0 ? "已掌握":WristEvent.dayKey(planned)
            defaults.set(try JSONEncoder().encode(list),forKey:prefix(store)+"mistakes")
            NotificationCenter.default.post(name:received,object:owner)
            return true
        case "flash":
            guard case .grade(let grade)?=x.result,let card=x.card,let text=x.front else{return false}
            let k=ns+"flash"
            var deck=defaults.dictionary(forKey:k) ?? [:]
            deck[card]=["front":text,"subject":x.subject ?? "","result":grade,"due":x.at+[0,180000,86400000][grade]] as [String:Any]
            defaults.set(deck,forKey:k)
            return true
        default:return false
        }
    }
}
