import Foundation

@main
enum TodayButlerPlannerSelfTest {
    static func main() {
        let fixed = TodayButlerPlanner.Candidate(id: "test-fixed", title: "虚构物理作业", subject: "物理",
            isLocked: true, isRequired: true, scheduledMinute: 1140, estimate: 25, floor: "画一张受力图")
        let unknown = TodayButlerPlanner.Candidate(id: "test-unknown", title: "虚构化学练习", subject: "化学",
            isLocked: false, isRequired: false, scheduledMinute: nil, estimate: nil, floor: nil)
        let light = TodayButlerPlanner.recommend([unknown, fixed], budget: 5, nowMinute: 1200, preferredSubject: "化学")
        precondition(light.pending == 2 && light.knownMinutes == 25 && light.unknownEstimates == 1)
        precondition(light.recommendation?.candidate.id == "test-fixed")
        precondition(light.recommendation?.minutes == 5 && light.recommendation?.floor == "画一张受力图")
        precondition(light.recommendation?.reasons.contains("原定 19:00 开始，当前已到该时段") == true)
        let full = TodayButlerPlanner.recommend([fixed], budget: 30, nowMinute: 1000, preferredSubject: nil)
        precondition(full.recommendation?.minutes == 25 && full.recommendation?.floor == nil)
        precondition(full.recommendation?.reasons.contains("原定 19:00 开始，当前已到该时段") == false)
        let unestimated = TodayButlerPlanner.recommend([unknown], budget: 30, nowMinute: 1000, preferredSubject: nil)
        precondition(unestimated.unknownEstimates == 1 && unestimated.recommendation?.minutes == nil)
        precondition(TodayButlerPlanner.recommend([fixed], budget: 0, nowMinute: 1200, preferredSubject: nil).recommendation == nil)
        precondition(TodayButlerPlanner.recommend([], budget: 15, nowMinute: 1200, preferredSubject: nil).recommendation == nil)
        precondition(TodayButlerPlanner.scheduledMinute("23:59") == 1439)
        precondition(TodayButlerPlanner.scheduledMinute("25:99") == nil)
        precondition(TodayButlerPlanner.questionOnly("  虚构题目  ") == "虚构题目")
        precondition(TodayButlerPlanner.questionOnly(String(repeating: "题", count: 500)).count == 180)
        print("TodayButlerPlanner standalone checks passed.")
    }
}
