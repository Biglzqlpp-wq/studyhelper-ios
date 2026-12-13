import Foundation

enum StudyPrintKind: String, CaseIterable, Identifiable {
    case mistakes
    case formulas
    case recitation
    case weekly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mistakes: return "错题练习册"
        case .formulas: return "公式清单"
        case .recitation: return "古诗文背诵稿"
        case .weekly: return "一周任务表"
        }
    }

    var subtitle: String {
        switch self {
        case .mistakes: return "按科目与错因整理，可隐藏答案直接重做"
        case .formulas: return "六科常用公式与适用条件，一页页背"
        case .recitation: return "必背篇目全文 + 易错字 + 默写自测"
        case .weekly: return "本周任务、时段与完成状态"
        }
    }

    var icon: String {
        switch self {
        case .mistakes: return "exclamationmark.bubble"
        case .formulas: return "function"
        case .recitation: return "text.book.closed"
        case .weekly: return "calendar"
        }
    }
}

struct StudyPrintDocument {
    let kind: StudyPrintKind
    let title: String
    let subtitle: String
    let html: String
    let itemCount: Int
    let estimatedPages: Int
}

struct MistakePrintOptions {
    var subject: String = ""
    /// nil = 全部；7 / 30 = 最近 N 天。
    var recentDays: Int? = 30
    var includeAnswers: Bool = false
    var includeAnalysis: Bool = false
    var includeTag: Bool = true
}

enum StudyPrintBuilder {
    // MARK: - 错题练习册

    static func mistakes(records: [ExamMistakeRecord],
                         options: MistakePrintOptions,
                         reference: Date = Date()) -> StudyPrintDocument {
        var rows = records
        if !options.subject.isEmpty {
            rows = rows.filter { $0.subjectText == options.subject }
        }
        if let days = options.recentDays {
            let cutoff = Calendar.current.date(byAdding: .day, value: -(days - 1), to: reference) ?? reference
            let cutoffKey = TaskDate.dayFormatter.string(from: cutoff)
            rows = rows.filter { record in
                let raw = record.lastWrongAt.isEmpty ? record.firstWrongAt : record.lastWrongAt
                guard let date = MistakeDate.parse(raw) else { return true }
                return TaskDate.dayFormatter.string(from: date) >= cutoffKey
            }
        }
        rows.sort { $0.lastWrongAt > $1.lastWrongAt }

        let subjectText = options.subject.isEmpty ? "全部科目" : options.subject
        let rangeText = options.recentDays.map { "最近 \($0) 天" } ?? "全部时间"
        let subtitle = "\(subjectText) · \(rangeText) · \(options.includeAnswers ? "含答案" : "隐藏答案")"

        var body = ""
        if rows.isEmpty {
            body = "<p class=\"empty\">这个范围里还没有错题。换个科目或时间范围再试。</p>"
        } else {
            for (index, record) in rows.enumerated() {
                body += mistakeBlock(index + 1, record, options)
            }
        }

        let html = page(title: "错题练习册",
                        subtitle: subtitle,
                        meta: "共 \(rows.count) 题 · 生成于 \(TaskDate.stampFormatter.string(from: Date()))",
                        body: body,
                        footer: "学习助手 · 错题练习册")
        return StudyPrintDocument(kind: .mistakes, title: "错题练习册", subtitle: subtitle,
                                  html: html, itemCount: rows.count,
                                  estimatedPages: max(1, rows.count / 4 + (rows.count % 4 == 0 ? 0 : 1)))
    }

    private static func mistakeBlock(_ number: Int,
                                     _ record: ExamMistakeRecord,
                                     _ options: MistakePrintOptions) -> String {
        var meta: [String] = [record.subjectText]
        if !record.pointText.isEmpty { meta.append(record.pointText) }
        meta.append(record.typeText)
        if options.includeTag {
            meta.append(MistakeReasonTag.resolve(record.reasonTag).title)
        }
        if record.repeatCount > 1 { meta.append("错 \(record.repeatCount) 次") }

        var html = "<div class=\"item\">"
        html += "<div class=\"item-meta\">\(escape(meta.joined(separator: " · ")))</div>"
        html += "<div class=\"stem\"><span class=\"no\">\(number).</span> \(escape(record.stem))</div>"
        if !record.options.isEmpty {
            html += "<div class=\"options\">"
            for option in record.options {
                let key = option.k.isEmpty ? "" : "\(option.k). "
                html += "<div class=\"option\">\(escape(key + option.v))</div>"
            }
            html += "</div>"
        }
        html += "<div class=\"write-line\">作答：</div>"
        html += "<div class=\"write-line\">　</div>"
        if options.includeAnswers {
            html += "<div class=\"answer\">参考答案：\(escape(record.answer.isEmpty ? "（题库暂无答案）" : record.answer))</div>"
        }
        if options.includeAnalysis, !record.analysis.isEmpty {
            html += "<div class=\"analysis\">解析：\(escape(record.analysis))</div>"
        }
        if !options.includeAnswers || !options.includeAnalysis {
            html += "<div class=\"review\">重做记录：第 1 次 ______　第 2 次 ______　复盘 ______</div>"
        }
        html += "</div>"
        return html
    }

    // MARK: - 公式清单

    static func formulas(subjects: Set<String>) -> StudyPrintDocument {
        let items = FormulaLibrary.items(subjects: subjects)
        let subjectText = subjects.isEmpty ? "全部科目" : subjects.sorted().joined(separator: " / ")
        var body = ""
        if items.isEmpty {
            body = "<p class=\"empty\">还没有选中科目。</p>"
        } else {
            let grouped = Dictionary(grouping: items) { $0.subject }
            for subject in grouped.keys.sorted() {
                let subjectItems = grouped[subject] ?? []
                body += "<h2 class=\"subject\">\(escape(subject))</h2>"
                let chapters = Dictionary(grouping: subjectItems) { $0.chapter }
                for chapter in chapters.keys.sorted() {
                    body += "<h3 class=\"chapter\">\(escape(chapter))</h3>"
                    body += "<table class=\"formula-table\"><thead><tr><th style=\"width:24%\">结论</th>"
                    body += "<th style=\"width:40%\">公式</th><th style=\"width:36%\">适用条件 / 提醒</th></tr></thead><tbody>"
                    for item in chapters[chapter] ?? [] {
                        body += "<tr><td class=\"f-title\">\(escape(item.title))</td>"
                        body += "<td class=\"f-body\">\(escape(item.formula))</td>"
                        body += "<td class=\"f-note\">\(escape(item.condition))<br/>\(escape(item.tip))</td></tr>"
                    }
                    body += "</tbody></table>"
                }
            }
        }
        let html = page(title: "公式清单",
                        subtitle: "\(subjectText) · 共 \(items.count) 条",
                        meta: "建议按章节遮盖公式自测，再对照适用条件。",
                        body: body,
                        footer: "学习助手 · 公式清单")
        return StudyPrintDocument(kind: .formulas, title: "公式清单",
                                  subtitle: "\(subjectText) · 共 \(items.count) 条",
                                  html: html, itemCount: items.count,
                                  estimatedPages: max(1, items.count / 14 + 1))
    }

    // MARK: - 古诗文背诵稿

    static func recitation(category: String = "",
                           includeAnswers: Bool = true) -> StudyPrintDocument {
        let all = ReciteLibrary.passages
        let passages = category.isEmpty ? all : all.filter { $0.category == category }
        var body = ""
        if passages.isEmpty {
            body = "<p class=\"empty\">这个分类下还没有篇目。</p>"
        } else {
            for (index, passage) in passages.enumerated() {
                body += "<div class=\"passage\">"
                body += "<div class=\"passage-title\">\(index + 1). \(escape(passage.title))</div>"
                body += "<div class=\"passage-meta\">\(escape(passage.subtitle)) · \(escape(passage.category))</div>"
                for paragraph in passage.paragraphs {
                    body += "<p class=\"passage-text\">\(escape(paragraph))</p>"
                }
                if !passage.guide.errors.isEmpty {
                    body += "<div class=\"errors\">易错字：\(escape(passage.guide.errors.joined(separator: "　")))</div>"
                }
                if !passage.questions.isEmpty {
                    body += "<div class=\"quiz-title\">默写自测</div>"
                    for (qIndex, question) in passage.questions.enumerated() {
                        body += "<div class=\"quiz\">\(qIndex + 1)) \(escape(question.prompt))</div>"
                        body += "<div class=\"quiz-line\">　</div>"
                        body += "<div class=\"quiz-line\">　</div>"
                        if includeAnswers, !question.answer.isEmpty {
                            body += "<div class=\"quiz-answer\">参考答案：\(escape(question.answer))</div>"
                        }
                    }
                }
                body += "</div>"
            }
        }
        let label = category.isEmpty ? "全部必背篇目" : category
        let subtitle = "\(label) · \(passages.count) 篇"
        let html = page(title: "古诗文背诵稿",
                        subtitle: subtitle,
                        meta: "先通读，再遮住原文用下面的默写题自测。",
                        body: body,
                        footer: "学习助手 · 古诗文背诵稿")
        return StudyPrintDocument(kind: .recitation, title: "古诗文背诵稿",
                                  subtitle: subtitle, html: html,
                                  itemCount: passages.count,
                                  estimatedPages: max(1, passages.count / 2))
    }

    // MARK: - 一周任务表

    static func weekly(tasks: [PlanTask],
                       status: (String) -> String,
                       reference: Date = Date()) -> StudyPrintDocument {
        let range = weekRange(reference)
        let rows = tasks.filter { range.taskKeys.contains($0.date) }
            .sorted { left, right in
                if left.date == right.date {
                    return slotOrder(left.slot) < slotOrder(right.slot)
                }
                return left.date < right.date
            }

        var body = ""
        if rows.isEmpty {
            body = "<p class=\"empty\">本周还没有安排任务。</p>"
        } else {
            let grouped = Dictionary(grouping: rows) { $0.date }
            for (index, taskKey) in range.taskKeys.enumerated() {
                guard let dayTasks = grouped[taskKey], !dayTasks.isEmpty else { continue }
                let fullKey = range.keys.indices.contains(index) ? range.keys[index] : taskKey
                body += "<h3 class=\"chapter\">\(escape(dateLabel(fullKey)))　<span class=\"day-en\">\(escape(taskKey))</span></h3>"
                body += "<table class=\"task-table\"><thead><tr>"
                body += "<th style=\"width:12%\">时段</th><th style=\"width:42%\">任务</th>"
                body += "<th style=\"width:12%\">类型</th><th style=\"width:12%\">预计</th>"
                body += "<th style=\"width:22%\">状态 / 勾选</th></tr></thead><tbody>"
                for task in dayTasks {
                    let state = status(task.id)
                    let stateText: String
                    switch state {
                    case "done": stateText = "✓ 已完成"
                    case "running": stateText = "进行中"
                    case "paused": stateText = "已暂停"
                    default: stateText = "□ 待办"
                    }
                    body += "<tr><td>\(escape(task.slot))</td>"
                    body += "<td class=\"task-name\">\(escape(task.name))</td>"
                    body += "<td>\(escape(task.type ?? ""))</td>"
                    body += "<td>\(task.plannedMinutes.map { "\($0) 分" } ?? "—")</td>"
                    body += "<td>\(escape(stateText))</td></tr>"
                }
                body += "</tbody></table>"
            }
        }

        let subtitle = "\(range.start) ~ \(range.end) · \(rows.count) 项任务"
        let html = page(title: "一周任务表",
                        subtitle: subtitle,
                        meta: "周一到周日，按日期与时段排序。",
                        body: body,
                        footer: "学习助手 · 一周任务表")
        return StudyPrintDocument(kind: .weekly, title: "一周任务表",
                                  subtitle: subtitle, html: html,
                                  itemCount: rows.count,
                                  estimatedPages: max(1, rows.count / 12 + 1))
    }

    // MARK: - 工具

    struct WeekRange {
        let start: String
        let end: String
        let keys: [String]
        /// 任务存档用「MM.dd」作日期键，和完整日期的 keys 一一对应。
        let taskKeys: [String]
    }

    static func weekRange(_ reference: Date = Date()) -> WeekRange {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let startOfDay = calendar.startOfDay(for: reference)
        let weekday = calendar.component(.weekday, from: startOfDay)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: startOfDay) ?? startOfDay
        var keys: [String] = []
        var taskKeys: [String] = []
        for index in 0..<7 {
            let day = calendar.date(byAdding: .day, value: index, to: monday) ?? monday
            keys.append(TaskDate.dayFormatter.string(from: day))
            taskKeys.append(TaskDate.taskFormatter.string(from: day))
        }
        return WeekRange(start: keys.first ?? "", end: keys.last ?? "",
                         keys: keys, taskKeys: taskKeys)
    }

    private static func slotOrder(_ slot: String) -> Int {
        switch slot {
        case "上午": return 0
        case "下午": return 1
        case "晚上": return 2
        default: return 3
        }
    }

    private static func dateLabel(_ key: String) -> String {
        guard let date = TaskDate.dayFormatter.date(from: key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func page(title: String,
                             subtitle: String,
                             meta: String,
                             body: String,
                             footer: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8"/>
        <style>
        @page { size: A4; margin: 16mm 14mm 16mm 14mm; }
        * { box-sizing: border-box; }
        body { font-family: -apple-system, "PingFang SC", "Hiragino Sans GB", sans-serif;
               color: #111; font-size: 11.5pt; line-height: 1.62; margin: 0; }
        .doc-head { border-bottom: 2px solid #111; padding-bottom: 10px; margin-bottom: 14px; }
        .doc-title { font-size: 22pt; font-weight: 700; letter-spacing: 1px; }
        .doc-sub { font-size: 10.5pt; color: #444; margin-top: 4px; }
        .doc-meta { font-size: 9pt; color: #777; margin-top: 6px; }
        .item { border: 1px solid #d8d8d8; padding: 10px 12px; margin-bottom: 10px;
                page-break-inside: avoid; }
        .item-meta { font-size: 9pt; color: #666; margin-bottom: 5px; }
        .stem { font-size: 11.5pt; line-height: 1.6; }
        .no { font-weight: 700; }
        .options { margin: 6px 0 4px 18px; }
        .option { font-size: 10.5pt; margin: 2px 0; }
        .write-line { border-bottom: 1px solid #cfcfcf; height: 22px; margin-top: 6px; }
        .answer { margin-top: 8px; font-size: 10.5pt; background: #f4f4f4; padding: 6px 8px; }
        .analysis { margin-top: 6px; font-size: 10pt; color: #333; }
        .review { margin-top: 8px; font-size: 9pt; color: #777; }
        .empty { color: #666; font-size: 11pt; padding: 16px 0; }
        .subject { font-size: 15pt; margin: 18px 0 6px; padding-bottom: 3px;
                   border-bottom: 1px solid #999; page-break-after: avoid; }
        .chapter { font-size: 11.5pt; margin: 12px 0 5px; page-break-after: avoid; }
        .day-en { font-size: 8.5pt; color: #888; font-weight: 400; }
        table { width: 100%; border-collapse: collapse; margin-bottom: 8px; }
        th, td { border: 1px solid #cfcfcf; padding: 5px 6px; vertical-align: top;
                 font-size: 9.5pt; text-align: left; }
        th { background: #f0f0f0; font-weight: 600; }
        .f-title { font-weight: 600; }
        .f-body { font-family: "Times New Roman", "STSong", serif; font-size: 10.5pt; }
        .f-note { color: #444; font-size: 9pt; }
        .passage { page-break-inside: avoid; margin-bottom: 18px; }
        .passage-title { font-size: 14pt; font-weight: 700; }
        .passage-meta { font-size: 9pt; color: #666; margin: 2px 0 8px; }
        .passage-text { text-indent: 2em; margin: 0 0 6px; }
        .errors { font-size: 9.5pt; color: #7a2b2b; margin-top: 6px; }
        .quiz-title { margin-top: 10px; font-weight: 600; font-size: 10.5pt; }
        .quiz { margin-top: 6px; font-size: 10pt; }
        .quiz-line { border-bottom: 1px solid #cfcfcf; height: 24px; }
        .quiz-answer { font-size: 9pt; color: #555; margin-top: 2px; }
        .doc-footer { margin-top: 16px; padding-top: 6px; border-top: 1px solid #ddd;
                      font-size: 8.5pt; color: #888; text-align: center; }
        </style>
        </head>
        <body>
        <div class="doc-head">
          <div class="doc-title">\(escape(title))</div>
          <div class="doc-sub">\(escape(subtitle))</div>
          <div class="doc-meta">\(escape(meta))</div>
        </div>
        \(body)
        <div class="doc-footer">\(escape(footer))</div>
        </body>
        </html>
        """
    }
}

extension StudyPrintBuilder {
    static func schoolChecklist(_ tasks: [PlanTask], on date: Date, weekly: Bool, compact: Bool,
                                title original: String, blanks: Int) -> StudyPrintDocument {
        let name = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? (weekly ? "一周学习清单" : "在校学习清单") : String(name.prefix(32))
        let calendar = Calendar.current
        let offset = weekly ? -((calendar.component(.weekday, from: date) + 5) % 7) : 0
        var content = ""
        var count = 0
        var dates = [String]()
        func line(_ checkbox: String, _ code: String, _ name: String) -> String {
            "<tr><td>\(checkbox)</td><td>\(code)</td><td>\(escape(name))</td><td></td><td></td></tr>"
        }
        for i in 0..<(weekly ? 7 : 1) {
            guard let day = calendar.date(byAdding: .day, value: i + offset, to: date) else { continue }
            let iso = TaskDate.dayKey(for: day)
            dates.append(iso)
            let dayTasks = tasks.filter { $0.matchesDay(day) }
            let mark = weekly ? String(Array("一二三四五六日")[i]) + " □" : "□"
            if dayTasks.isEmpty && weekly { content += line(mark, "", "") }
            for task in dayTasks {
                count += 1
                content += line(mark, SchoolCode.make(iso, task), [task.slot, task.name].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        for _ in 0..<max(0, min(20, blanks)) { content += line("□","","") }
        let caption = weekly ? (dates.first ?? "") + " 至 " + (dates.last ?? "") : TaskDate.dayKey(for: date)
        let html = """
        <!DOCTYPE html><html lang="zh-CN"><head><meta charset="UTF-8"><style>
        body{font-family:-apple-system,"PingFang SC",sans-serif;font-size:\(compact ? 9 : 11)pt;color:#17191c}
        h1{font-size:\(compact ? 15 : 18)pt;margin:5pt 0}table{table-layout:fixed;width:100%;border-collapse:collapse}
        thead{display:table-header-group}th,td{padding:3pt;border:0.6pt solid #444;word-break:break-all;height:\(compact ? 17 : 21)pt}
        tr{page-break-inside:avoid}p{margin:6pt 0}header{border-top:1.5pt solid #111;padding-top:4pt;letter-spacing:1pt;font-size:8pt}
        </style></head><body><header>STUDY HELPER　/　TODAY OS</header>
        <h1>\(escape(title))</h1><p>\(caption)　·　只填未计时部分。</p>
        <table><thead><tr><th width="14%">\(weekly ? "周 / 勾" : "完成")</th><th width="13%">编号</th><th>任务 / 时段</th><th width="25%">教辅 / 卷号</th><th width="12%">分钟</th></tr></thead><tbody>\(content)</tbody></table>
        <p>回家后打开「在校完成」，选学习日期，输入四位编号，核对后记入。</p></body></html>
        """
        return StudyPrintDocument(kind: .weekly, title: title, subtitle: caption,
                                  html: html, itemCount: count, estimatedPages: max(1, (count + blanks + 19) / 20))
    }
}
