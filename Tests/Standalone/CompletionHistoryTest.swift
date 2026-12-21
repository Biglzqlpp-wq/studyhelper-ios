import Foundation

@main
struct CompletionHistoryTest {
    static func main() {
        let firstLog: [String:Any] = ["taskId":"same","completedAt":"2026/12/21 20:00:00","status":"已完成","minutes":29.7]
        let secondLog: [String:Any] = ["taskId":"same","completedAt":"2026-12-21 21:00:00","status":"done","minutes":25.8]
        let totals = CompletionHistory.weeklyLog([firstLog,secondLog,firstLog,
            ["completedAt":"2026/12/22 00:00:00","status":"done","minutes":10],
            ["completedAt":"2026/12/21 18:00:00","status":"done","minutes":20,"from":"school-v1"]],
            today:"2026-12-21")
        precondition(totals.daily == ["2026-12-21":55.5] && totals.done["2026-12-21"] == 2)
        precondition(totals.finished == ["same"])
        let now = TaskDate.dayFormatter.date(from:"2027-01-03")!
        var item: [String:Any] = ["task":"力学","status":"已完成","completedAt":"2026/12/28 20:00:00","minutes":25]
        let old = item
        CompletionHistory.set(true,in:&item)
        let key = item["independentReviewId"] as? String
        precondition(key?.isEmpty == false)
        var first = CompletionHistory([item,old],owner:"a",now:now)
        precondition(first.ai == 1 && first.solo == 0 && first.unknown == 1)
        let saved = first.recent.first { $0.assisted == true }!
        precondition(saved.matches([item,old]) && !saved.matches([old,item]))
        CompletionHistory.set(false,in:&item)
        precondition(!saved.matches([item,old]) && item["minutes"] as? Int == 25)
        var records = Array(repeating:item,count:42)
        records.append(["status":"已终止","completedAt":"2027-01-03 12:00:00"])
        records.append(["status":"done","completedAt":"2027-01-04 12:00:00"])
        records.append(["status":"已完成","completedAt":"2026/12/27 23:59:00"])
        records.append(["status":"已完成","completedAt":"无日期"])
        first = CompletionHistory(records,owner:"a",now:now)
        precondition(first.solo == 42 && first.ai == 0 && first.unknown == 0)
        CompletionHistory.set(nil,in:&item)
        precondition(item["aiAssisted"] == nil)
        CompletionHistory.set(true,in:&item)
        precondition(item["independentReviewId"] as? String == key)
        let monday=TaskDate.dayFormatter.date(from:"2027-01-04")!
        let monthly=CompletionHistory(records,owner:"a",now:monday,rollingMonth:true)
        let current=CompletionHistory(records,owner:"a",now:monday)
        precondition(monthly.recent.count==44 && current.recent.count==1)
        precondition(monthly.recent[0].owner=="a" && monthly.recent[0].at.hasPrefix("2027-01-04"))
        let later=TaskDate.dayFormatter.date(from:"2027-01-27")!
        precondition(CompletionHistory([item],owner:"a",now:later,rollingMonth:true).recent.isEmpty)
        print("Completion history checks passed")
    }
}
