import Foundation

@main
struct ClientParityTest {
    static func main() throws {
        let sample = """
        # 测试
        **要点** 与 [讲义](https://example.org)
        - 第一项
        2. 第二项
        > 引用
        ```swift
        print("code-only")
        ```
        ---
        \\frac{1}{2} × 2 = 1，速度 25%，x²
        """
        let parts = AnswerContent.blocks(sample)
        precondition(parts.count == 8 && parts[0] == .title(1, "测试"))
        precondition(parts[2] == .item("•", "第一项") && parts[3] == .item("2.", "第二项"))
        precondition(parts[4] == .quote("引用") && parts[5] == .code("swift", "print(\"code-only\")"))
        precondition(parts[6] == .rule)
        let speech = AnswerContent.spoken(sample).joined()
        for s in ["要点", "讲义", "2 分之 1", "乘以", "百分之25", "平方"] { precondition(speech.contains(s)) }
        for s in ["**", "https:", "code-only", "```"] { precondition(!speech.contains(s)) }
        precondition(AnswerContent.blocks("~~~\na < b").last == .code("", "a < b"))
        precondition(AnswerContent.spoken("```\nabc\n```").isEmpty)
        precondition(AnswerContent.spoken(String(repeating: "分", count: 400)).map(\.count) == [180, 180, 40])
        precondition(StudyChatOptions.strengths == ["low", "high", "max"])
        for s in StudyChatOptions.strengths {
            var body = [String: Any]()
            StudyChatOptions.configureDirect(&body, choice: "deepseek-reasoner", strength: s)
            precondition(body["model"] as? String == "deepseek-flash" && body["reasoning_effort"] as? String == s)
            precondition((body["thinking"] as? [String: String])?["type"] == "enabled")
            StudyChatOptions.configureDirect(&body, choice: "deepseek-chat", strength: s)
            precondition(body["reasoning_effort"] == nil && (body["thinking"] as? [String:String])?["type"] == "disabled")
        }
        precondition(StudyChatOptions.serviceModel("deepseek-v4-pro") == "deepseek-v4-pro")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
            cal.date(from: DateComponents(year: year, month: month, day: day, hour: 23))!
        }
        for start in [date(2026,12,31),date(2026,3,7),date(2026,11,1),date(2028,2,28)] {
            for days in [1,7,14,28,365] {
                let due = StudyDayRules.deadline(start:start, days:days, calendar:cal)!
                precondition(StudyDayRules.duration(start:start,due:due,calendar:cal) == days)
            }
            for days in [0, -1, 366] { precondition(StudyDayRules.deadline(start:start,days:days,calendar:cal) == nil) }
        }
        func day(_ d: Date) -> String {
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return "\(c.year!)-\(c.month!)-\(c.day!)"
        }
        var done: Set<String> = ["2026-12-30","2026-12-31"]
        let now = date(2027,1,1)
        precondition(StudyDayRules.streak(done,today:now,calendar:cal,key:day) == 2)
        done.insert(day(now))
        precondition(StudyDayRules.streak(done,today:now,calendar:cal,key:day) == 3)
        done.remove("2026-12-31")
        precondition(StudyDayRules.streak(done,today:now,calendar:cal,key:day) == 1)
        precondition(StudyDayRules.hasPractice(["[英语冲刺] 多邻国每日练习（Duolingo）"]))
        precondition(!StudyDayRules.hasPractice(["多邻国错题"]))
        precondition(StudyDayRules.flexibleTitle("天体运动",days:7) == "天体运动（7天弹性目标）")
        print("Parity PASS: Markdown, voice, model modes, strength, day bounds, streaks, cross-year and DST")
    }
}
