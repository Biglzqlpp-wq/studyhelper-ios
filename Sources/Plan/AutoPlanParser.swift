import Foundation

/// 完全本地的自然语言排程输入。只描述用户意图，不读写存档。
struct AutoPlanRequest: Equatable {
    enum DayPeriod: String, Equatable {
        case morning
        case afternoon
        case evening

        var slot: String {
            switch self {
            case .morning: return "上午"
            case .afternoon: return "下午"
            case .evening: return "晚上"
            }
        }

        var defaultStart: Int {
            switch self {
            case .morning: return 8 * 60
            case .afternoon: return 14 * 60
            case .evening: return 19 * 60
            }
        }

        var bounds: ClosedRange<Int> {
            switch self {
            case .morning: return 6 * 60...(12 * 60 - 1)
            case .afternoon: return 12 * 60...(18 * 60 - 1)
            case .evening: return 18 * 60...(24 * 60 - 1)
            }
        }
    }

    let date: Date
    let totalMinutes: Int
    let period: DayPeriod?
    /// 用户明确说出的开始时间；为 nil 时由排程器选择时段内的可用起点。
    let startMinute: Int?
    let subjects: [String]
    let startWasInferred: Bool
}

enum AutoPlanParseError: LocalizedError {
    case empty
    case missingDuration
    case invalidDuration
    case outOfRangeDuration
    case ambiguousDuration
    case invalidDate
    case pastDate
    case invalidTime
    case timeOutsidePeriod

    var errorDescription: String? {
        switch self {
        case .empty:
            return "先写一句想怎么学，例如「今晚 90 分钟」。"
        case .missingDuration:
            return "还缺少总时长，请加上 5–360 分钟，例如「90 分钟」或「2小时」。"
        case .invalidDuration:
            return "时长没有读清楚，请写「90 分钟」「1.5小时」这类格式。"
        case .outOfRangeDuration:
            return "总时长需在 5–360 分钟之间；休息也计入这个总窗口。"
        case .ambiguousDuration:
            return "检测到多个时长，请只保留一个总时长。"
        case .invalidDate:
            return "日期没有读清楚，可用「今天 / 明天 / 后天」或「MM.dd」。"
        case .pastDate:
            return "不能安排已经过去的日期，请换成今天或之后的日期。"
        case .invalidTime:
            return "开始时间没有读清楚，请用「7点」「19:30」或「晚上7点」。"
        case .timeOutsidePeriod:
            return "开始时间和时段不一致，请检查上午、下午或晚上的表述。"
        }
    }
}

/// 确定性解析：没有网络、模型或服务调用。
enum AutoPlanParser {
    static let subjectOrder = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) throws -> AutoPlanRequest {
        let text = normalize(raw)
        guard !text.isEmpty else { throw AutoPlanParseError.empty }

        let totalMinutes: Int
        do {
            totalMinutes = try parseDuration(text)
        } catch let error as AutoPlanParseError {
            throw error
        } catch {
            throw AutoPlanParseError.invalidDuration
        }

        let calendar = calendar
        let today = calendar.startOfDay(for: now)
        let date: Date
        let keywordPeriod: AutoPlanRequest.DayPeriod?
        do {
            (date, keywordPeriod) = try parseDate(text, today: today, calendar: calendar)
        } catch let error as AutoPlanParseError {
            throw error
        } catch {
            throw AutoPlanParseError.invalidDate
        }
        if date < today { throw AutoPlanParseError.pastDate }

        let explicitPeriod = parsePeriod(text) ?? keywordPeriod
        let time = try parseTime(text, explicitPeriod: explicitPeriod)
        let subjects = parseSubjects(text)
        return AutoPlanRequest(date: date,
                               totalMinutes: totalMinutes,
                               period: explicitPeriod ?? time.inferredPeriod,
                               startMinute: time.minute,
                               subjects: subjects,
                               startWasInferred: time.inferred)
    }

    // MARK: - 标准化

    private static func normalize(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            if scalar.value >= 0xFF01 && scalar.value <= 0xFF5E {
                out.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out.lowercased()
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "／", with: "/")
            .replacingOccurrences(of: "－", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 时长

    private static func parseDuration(_ text: String) throws -> Int {
        let pattern = #"([0-9]+(?:\.[0-9]+)?|[一二两三四五六七八九十百]+)\s*(个小时|小时|钟头|分钟|分|hrs?|hours?|h)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            throw AutoPlanParseError.invalidDuration
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else {
            // 输入里出现时长单位但没有数字时，给出格式错误而不是模糊的缺项提示。
            if text.contains("小时") || text.contains("分钟") || text.contains("钟头") {
                throw AutoPlanParseError.invalidDuration
            }
            throw AutoPlanParseError.missingDuration
        }
        guard matches.count == 1 else { throw AutoPlanParseError.ambiguousDuration }
        let match = matches[0]
        guard let numberRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let amount = parseNumber(String(text[numberRange])) else {
            throw AutoPlanParseError.invalidDuration
        }
        let unit = String(text[unitRange])
        let rawMinutes: Double
        if unit == "小时" || unit == "个小时" || unit == "钟头" || unit.hasPrefix("hour") || unit == "h" || unit.hasPrefix("hr") {
            rawMinutes = (amount * 60).rounded()
        } else {
            guard amount == amount.rounded() else { throw AutoPlanParseError.invalidDuration }
            rawMinutes = amount
        }
        guard rawMinutes.isFinite, (5...360).contains(rawMinutes) else {
            throw AutoPlanParseError.outOfRangeDuration
        }
        return Int(rawMinutes)
    }

    private static func parseNumber(_ token: String) -> Double? {
        if let value = Double(token) { return value }
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3,
                                       "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        guard !token.isEmpty, !token.contains("百") else { return nil }
        if let digit = digits[token.first!], token.count == 1 { return Double(digit) }
        guard token.contains("十") else { return nil }
        let parts = token.split(separator: "十", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let tens = parts[0].isEmpty ? 1 : (digits[parts[0].first!] ?? -1)
        let ones = parts[1].isEmpty ? 0 : (digits[parts[1].first!] ?? -1)
        guard tens > 0, ones >= 0, parts[0].count <= 1, parts[1].count <= 1 else { return nil }
        return Double(tens * 10 + ones)
    }

    // MARK: - 日期

    private static func parseDate(_ text: String, today: Date, calendar: Calendar)
        throws -> (Date, AutoPlanRequest.DayPeriod?) {
        if text.contains("后天") {
            return (addDays(1, to: addDays(1, to: today, calendar: calendar), calendar: calendar), nil)
        }
        if text.contains("明天") || text.contains("明晚") || text.contains("明早") {
            let period: AutoPlanRequest.DayPeriod? = text.contains("明晚") ? .evening
                : (text.contains("明早") ? .morning : nil)
            return (addDays(1, to: today, calendar: calendar), period)
        }
        if text.contains("今天") || text.contains("今晚") || text.contains("今早") {
            let period: AutoPlanRequest.DayPeriod? = text.contains("今晚") ? .evening
                : (text.contains("今早") ? .morning : nil)
            return (today, period)
        }

        let pattern = #"(?<![\d.:-])([0-9]{1,2})[./-]([0-9]{1,2})(?![\d.:-])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { throw AutoPlanParseError.invalidDate }
        // 三段数字日期或带年份的日期不在支持范围内，不能静默退回今天。
        let malformedPattern = #"(?<![\d.:-])[0-9]{1,4}(?:[./-][0-9]{1,2}){2,}(?![\d.:-])"#
        if let malformed = try? NSRegularExpression(pattern: malformedPattern),
           !malformed.matches(in: text, range: NSRange(text.startIndex..., in: text)).isEmpty {
            throw AutoPlanParseError.invalidDate
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        if matches.count > 1 { throw AutoPlanParseError.invalidDate }
        if let match = matches.first {
            guard let matchEnd = Range(match.range, in: text)?.upperBound else { throw AutoPlanParseError.invalidDate }
            let suffix = String(text[matchEnd...]).trimmingCharacters(in: .whitespaces)
            // 小数时长（如 1.5小时）不是 MM.dd 日期。
            if suffix.hasPrefix("小时") || suffix.hasPrefix("个小时") || suffix.hasPrefix("钟头")
                || suffix.hasPrefix("分钟") || suffix.hasPrefix("分")
                || suffix.hasPrefix("hour") || suffix.hasPrefix("hr") || suffix.hasPrefix("h") {
                return (today, nil)
            }
            guard let monthRange = Range(match.range(at: 1), in: text),
                  let dayRange = Range(match.range(at: 2), in: text),
                  let month = Int(text[monthRange]), let day = Int(text[dayRange]) else {
                throw AutoPlanParseError.invalidDate
            }
            var components = calendar.dateComponents([.year], from: today)
            components.month = month
            components.day = day
            guard let date = calendar.date(from: components),
                  calendar.component(.month, from: date) == month,
                  calendar.component(.day, from: date) == day else {
                throw AutoPlanParseError.invalidDate
            }
            return (calendar.startOfDay(for: date), nil)
        }
        if text.contains("月") || text.contains("日") || text.contains("周") || text.contains("星期") {
            throw AutoPlanParseError.invalidDate
        }
        return (today, nil)
    }

    private static func addDays(_ count: Int, to date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: count, to: date) ?? date
    }

    // MARK: - 时段与开始时间

    private static func parsePeriod(_ text: String) -> AutoPlanRequest.DayPeriod? {
        if text.contains("晚上") || text.contains("傍晚") || text.contains("夜里") { return .evening }
        if text.contains("下午") || text.contains("中午") { return .afternoon }
        if text.contains("上午") || text.contains("早上") || text.contains("早晨") { return .morning }
        return nil
    }

    private struct ParsedTime {
        let minute: Int?
        let inferredPeriod: AutoPlanRequest.DayPeriod?
        let inferred: Bool
    }

    private static func parseTime(_ text: String,
                                  explicitPeriod: AutoPlanRequest.DayPeriod?) throws -> ParsedTime {
        let pattern = #"(?<![\d])(早上|上午|早晨|中午|下午|傍晚|晚上|夜里)?\s*([0-9]{1,2})\s*(?:点|:)\s*([0-9]{1,2})?(?![\d])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { throw AutoPlanParseError.invalidTime }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count <= 1 else { throw AutoPlanParseError.invalidTime }
        guard let match = matches.first else {
            if text.contains("点") || text.contains(":") { throw AutoPlanParseError.invalidTime }
            return ParsedTime(minute: nil, inferredPeriod: nil, inferred: false)
        }
        guard let hourRange = Range(match.range(at: 2), in: text),
              let hour = Int(text[hourRange]), hour <= 23 else {
            throw AutoPlanParseError.invalidTime
        }
        var minute = 0
        if match.range(at: 3).location != NSNotFound,
           let minuteRange = Range(match.range(at: 3), in: text),
           let value = Int(text[minuteRange]), value <= 59 {
            minute = value
        } else if match.range(at: 3).location != NSNotFound {
            throw AutoPlanParseError.invalidTime
        }

        let nearbyPeriod: AutoPlanRequest.DayPeriod?
        if let range = Range(match.range(at: 1), in: text), !text[range].isEmpty {
            nearbyPeriod = parsePeriod(String(text[range]))
        } else {
            nearbyPeriod = nil
        }
        let period = explicitPeriod ?? nearbyPeriod
        var resolvedHour = hour
        var inferred = nearbyPeriod == nil
        if let period {
            switch period {
            case .morning:
                if resolvedHour > 12 { throw AutoPlanParseError.timeOutsidePeriod }
            case .afternoon:
                if resolvedHour < 12 { resolvedHour += 12 }
                if resolvedHour == 24 { throw AutoPlanParseError.invalidTime }
            case .evening:
                if resolvedHour < 12 { resolvedHour += 12 }
                if resolvedHour == 24 { throw AutoPlanParseError.invalidTime }
            }
        } else {
            // 无时段时采用常见中文口语：7–11 点为上午，1–6 点为下午/晚上。
            if resolvedHour >= 1 && resolvedHour <= 6 { resolvedHour += 12 }
        }
        let value = resolvedHour * 60 + minute
        if let period, !period.bounds.contains(value) { throw AutoPlanParseError.timeOutsidePeriod }
        return ParsedTime(minute: value,
                          inferredPeriod: period ?? AutoPlanRequest.DayPeriod.period(for: value),
                          inferred: inferred)
    }

    private static func parseSubjects(_ text: String) -> [String] {
        var found: [(String, Int)] = []
        for subject in subjectOrder {
            if let range = text.range(of: subject) { found.append((subject, text.distance(from: text.startIndex, to: range.lowerBound))) }
        }
        if text.contains("语数外") {
            found.append(contentsOf: [("语文", 0), ("数学", 0), ("英语", 0)])
        }
        var seen = Set<String>()
        return found.sorted { $0.1 < $1.1 }
            .compactMap { seen.insert($0.0).inserted ? $0.0 : nil }
    }
}

private extension AutoPlanRequest.DayPeriod {
    static func period(for minute: Int) -> Self {
        if minute >= 6 * 60 && minute < 12 * 60 { return .morning }
        if minute >= 12 * 60 && minute < 18 * 60 { return .afternoon }
        return .evening
    }
}
