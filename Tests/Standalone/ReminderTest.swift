import Foundation

@main
struct ReminderTest {
    static func main() {
        typealias R = ReminderLogic
        var checked = 0
        func check(_ pass: Bool, _ label: String) {
            precondition(pass, label)
            checked += 1
        }
        let now = R.date("2026-12-19","07:00",now:Date())!
        func at(_ t: String, _ day: String = "2026-12-19") -> Date { R.date(day,t,now:now)! }
        var task = PlanTask(date:"12.19",slot:"上午",name:"自测",type:nil,plannedMinutes:25,floor:nil,time:"09:30",fullDate:"2026-12-19")
        func events(_ t: PlanTask) -> [R.Item] {
            R.plan(tasks:[t],owner:"A",policy:.init(),now:now,limit:48).items
        }
        check(events(task).map(\.fire) == [at("09:30")],"start")
        check(!events(task)[0].body.contains(task.name),"lock screen")
        check(R.key(task,owner:"A") != R.key(task,owner:"B"),"account")
        check(R.date("2026-02-29","07:30",now:now) == nil,"date overflow")
        check(R.date("2028-02-29","23:59",now:now) != nil,"leap")
        for raw in ["24:00","13:60","-1:30","2:","20:00:55",":3:42"] { check(R.minute(raw) == nil,"invalid") }
        for m in 0..<1440 { check(R.minute(R.time(m)) == m,"minute") }
        var changed = task
        changed.time = "10:10"
        check(R.key(changed,owner:"A") != R.key(task,owner:"A"),"stale")
        changed.reminderTime = "08:22"
        check(events(changed).first?.fire == at("08:22"),"override")
        changed.reminderEnabled = false
        check(events(changed).isEmpty,"disabled")
        for s in ["done","stopped","running","已完成"] { check(!R.eligible(task,status:s),"state") }
        check(R.eligible(task,status:"paused"),"resume")
        changed = task
        changed.markedComplete = true
        check(events(changed).isEmpty,"complete")
        changed = task
        changed.fullDate = "2025-12-19"
        check(events(changed).isEmpty,"archived")
        changed.fullDate = "2027-01-01"
        check(events(changed).first?.fire == at("09:30","2027-01-01"),"year")
        changed.time = "22:30"
        check(events(changed).isEmpty,"quiet start")
        changed.time = "06:30"
        check(events(changed).count == 1,"quiet end")
        changed = task
        changed.studySegments = [.init(date:"2026-12-19",start:510,end:560),.init(date:"2026-12-19",start:810,end:840)]
        let slots = R.plan(tasks:[changed],owner:"A",policy:.init(early:true,followUp:true),now:now,limit:5) { _ in [[510,540],[810,820]] }
        check(slots.items.map(\.fire) == [at("08:30"),at("08:40"),at("13:30")] && slots.muted == 3,"breaks")
        check(R.plan(tasks:[task],owner:"A",policy:.init(),now:now,limit:4) { _ in [] }.items.isEmpty,"rest day")
        changed = task
        changed.time = nil
        check(events(changed)[0].fire == at("09:00"),"weekend")
        changed.dueDate = "2026-12-20"
        changed.dueTime = "14:00"
        check(events(changed).last?.fire == at("14:00","2026-12-20"),"due")
        changed = task
        changed.taskUUID = "another"
        let grouped = R.plan(tasks:[changed,task,task],owner:"A",policy:.init(),now:now,limit:48)
        check(grouped.items.count == 1 && grouped.items[0].keys.count == 2,"group and dedup")
        let one = R.plan(tasks:[task],owner:"A",policy:.init(early:true,followUp:true),now:now,limit:1)
        check(one.items[0].fire == at("09:30") && one.deferred == 2,"primary first")
        check(R.plan(tasks:[task],owner:"A",policy:.init(),now:now,limit:0).items.isEmpty,"no room")
        task.fullDate = "2026-12-21"
        let pack = R.plan(tasks:[task],owner:"A",policy:.init(paper:true),now:now,limit:4)
        check(pack.items.first?.fire == at("21:00","2026-12-20"),"school bag")
        print("Reminder checks passed", checked)
    }
}
