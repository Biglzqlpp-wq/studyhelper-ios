import Foundation

@main
struct StudioRuntimeTest {
    @MainActor
    static func main() throws {
        let js = StudyRuntime(resourceFolder: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/StudyFlow"))
        let start = 1_789_600_000_000
        let bank = try js.run("pick", ["subject":"地理", "topic":2, "rows":[], "count":3, "at":start], as:StudioQuestionSet.self)
        precondition(bank.questions.count == 3 && bank.questions.allSatisfy({ $0.topic == 2 }))
        let config: [String:Any] = ["mode":"drill", "subject":"地理", "target":90, "count":3, "questions":try js.json(bank.questions)]
        var session = try js.run("start", ["config":config,"at":start,"id":"test"], as: StudioSession.self)
        precondition(session.valid && session.current(StudioSession.date(start+3000)) == 3000)
        let choice = bank.questions[0].answer
        session = try js.run("act", ["op":"mark","choice":choice,"session":try js.json(session),"at":start+18000], as:StudioSession.self)
        precondition(session.feedback && session.phase == "paused" && session.splits[0].mark == "ok")
        session = try js.run("act", ["op":"finish","session":try js.json(session),"at":start+46000], as:StudioSession.self)
        let stats = try js.run("digest", ["records":try js.json([session]),"at":start+50000], as:StudioWeek.self)
        precondition(stats.total == 18000 && stats.attempts == 1 && stats.days.count == 7)
        let input: [[String:Any]] = [["name":"数学整卷","plan":120,"id":"p"],["name":"地理作业","plan":23,"id":"g"]]
        let plan = try js.run("plan", ["tasks":input,"budget":30,"start":1140], as:StudioPlan.self)
        precondition(plan.study == 23 && plan.items.first?.id == "g" && plan.deferred.first?.id == "p")
        precondition(LedgerMath.parse("12.08") == 1208 && LedgerMath.parse("0.005") == nil)
        precondition(LedgerMath.validDay("2024-02-29") && !LedgerMath.validDay("2026-02-29"))
        var goal = SavingsGoalItem(id:"g", title:"书", purpose:"", targetCents:10000, savedCents:3333, stageCount:3, achievedStage:0)
        precondition(goal.nextStageTargetCents == 3334 && goal.currentStageReached == 0)
        goal.apply(1, from:"a", day:"2026-12-01", at:"2026-12-01T11:00:00.000Z")
        goal.apply(50, from:"b", day:"2026-12-02", at:"2026-12-02T11:00:00.000Z")
        let savings = LedgerMath.Savings(goals:[goal],budget:1000,budgetAt:nil)
        precondition(LedgerMath.savings(from:savings.records())?.goals.first?.savedCents == 3384)
        precondition(LedgerMath.allowance(budget:1000,spent:800,free:120,days:3) == 40)
        print("Studio and ledger runtime PASS")
    }
}