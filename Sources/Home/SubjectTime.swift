import Foundation

/// 科目用时。计时从完成记录派生，手动和复习用时保留在 `ios.subjectTime`，字段对齐 PRD 6.5。
struct SubjectTimeEntry: Identifiable, Equatable {
    let id: String
    let date: String        // yyyy-MM-dd
    let subject: String
    let minutes: Int
    let source: String      // timer / manual / ocr
    let at: String
    let note: String
}

struct SubjectTotal: Identifiable {
    let subject: String
    let minutes: Int
    let sources: [String]

    var id: String { subject }
    var sourceText: String {
        let names = sources.map { source in
            switch source {
            case "timer": return "计时"
            case "school": return "校内补录"
            case "ocr": return "截图导入"
            case "review": return "考点复习"
            default: return "手动"
            }
        }
        return Set(names).sorted().joined(separator: " + ")
    }
}

@MainActor
enum SubjectTimeData {
    static let storageKey = "ios.subjectTime"
    static let subjects = QuickWeekEngine.knownSubjects
    private static weak var lastStore:LocalStore?
    private static var lastVersion = -1
    private static var lastDay=""
    private static var cached:[SubjectTimeEntry]=[]

    static func load(_ store: LocalStore) -> [SubjectTimeEntry] {
        let today=TaskDate.dayKey(for:Date())
        if lastStore===store && lastDay==today && lastVersion==store.dataVersion {return cached}
        let manual=store.rawValue(forKey:storageKey) as? [[String:Any]] ?? []
        let records=store.rawValue(forKey:"完成记录") as? [[String:Any]] ?? []
        let view=QuickWeekEngine.workload("ledger",["today":today,"records":records,"manual":manual])
        let rows=view?["entries"] as? [[String:Any]] ?? manual
        cached=rows.compactMap { row in
            guard let date = row["date"] as? String,
                  let subject = row["subject"] as? String,
                  let minutes = row["minutes"] as? NSNumber else { return nil }
            return SubjectTimeEntry(id: row["id"] as? String ?? UUID().uuidString,
                                    date: date,
                                    subject: subject,
                                    minutes: minutes.intValue,
                                    source: row["source"] as? String ?? "manual",
                                    at: row["at"] as? String ?? "",
                                    note: row["note"] as? String ?? "")
        }
        lastStore=store
        lastDay=today
        lastVersion=store.dataVersion
        return cached
    }

    static func add(subject: String, minutes: Int, date: String,
                    source: String = "manual", note: String = "",
                    store: LocalStore) {
        guard minutes > 0, !subject.isEmpty else { return }
        var rows: [[String: Any]] = (store.rawValue(forKey: storageKey) as? [[String: Any]]) ?? []
        rows.append([
            "id": UUID().uuidString,
            "date": date,
            "subject": subject,
            "minutes": minutes,
            "source": source,
            "at": TaskDate.stampFormatter.string(from: Date()),
            "note": note
        ])
        store.setRawValue(rows, forKey: storageKey)
    }

    /// 最近 `days` 天（含今天）按科目汇总。
    static func summary(_ store: LocalStore, days: Int, today: String = VocabDate.key()) -> [SubjectTotal] {
        let from = VocabDate.days(-(max(1, days) - 1), from: today)
        let entries = load(store).filter { $0.date >= from && $0.date <= today }

        var minutes: [String: Int] = [:]
        var sources: [String: Set<String>] = [:]
        for entry in entries {
            minutes[entry.subject, default: 0] += entry.minutes
            sources[entry.subject, default: []].insert(entry.source)
        }
        return minutes
            .map { SubjectTotal(subject: $0.key,
                                minutes: $0.value,
                                sources: Array(sources[$0.key] ?? [])) }
            .sorted { $0.minutes > $1.minutes }
    }

    /// 有记录但最近 `days` 天断档的科目。
    static func gaps(_ store: LocalStore, days: Int = 3, today: String = VocabDate.key()) -> [String] {
        let entries = load(store).filter { $0.date<=today && $0.minutes>0 }
        guard !entries.isEmpty else { return [] }
        let from = VocabDate.days(-(days - 1), from: today)
        let recent = Set(entries.filter { $0.date >= from }.map(\.subject))
        let historical = Set(entries.map(\.subject))
        return subjects.filter { historical.contains($0) && !recent.contains($0) }
    }
}
