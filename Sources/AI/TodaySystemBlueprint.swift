import Foundation
import SwiftUI

// MARK: - Today OS 全系统脱敏状态快照构建器（喂给 DeepSeek）+ 本地同协议详细分时段作战蓝图引擎

struct DetailedBlueprintBlock: Identifiable {
    let id = UUID()
    let timeRange: String
    let minutes: Int
    let badge: String
    let title: String
    let steps: [String]
    let verifyRule: String
    let actionLabel: String
    let actionKind: BlueprintActionKind
}

enum BlueprintActionKind {
    case focus
    case doSports
    case bookshelf
    case ledgerDeposit
    case biliStudy(String)
}

struct DetailedActionBlueprint {
    let diagnosis: String
    let blocks: [DetailedBlueprintBlock]
}

@MainActor
enum TodaySystemContextBuilder {
    /// 生成约 300 tokens 的精炼脱敏系统实时状态，让 DeepSeek 真正懂用户整套 Today OS
    static func buildSnapshot(store: LocalStore, budgetMinutes: Int) -> String {
        let deep = TodayDeepIntelligenceEngine.shared
        deep.recompute(store: store)
        let sports = DoSportsStore.shared
        let bili = BiliUsageTracker.shared
        let ledger = PersonalLedgerSummaryStore.shared
        let countdown = ExamCountdownStore.shared
        let shelf = BookshelfComicsStore.shared

        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
        fmt.dateFormat = "HH:mm"
        let nowText = fmt.string(from: Date())

        var lines: [String] = []
        lines.append("【Today OS 全系统实时状态】")
        lines.append("- 当前时间(东八区): \(nowText)，可用预算: \(budgetMinutes)分钟，距\(countdown.examName): \(countdown.daysRemaining)天")
        lines.append("- 心流就绪度: \(deep.readiness.score)/100 (\(deep.readiness.band))，今日运动: \(sports.todayMinutes)分钟，B站今日: 学习\(bili.todayStudyMinutes)m / 娱乐\(bili.todayLeisureMinutes)m")
        if !deep.weakSubjectKeywords.isEmpty {
            lines.append("- 成绩得分率最薄弱学科: \(deep.weakSubjectKeywords.joined(separator: "、"))")
        }
        let topBooks = shelf.items
            .filter { deep.bookRelevanceScore($0.title) > 0 }
            .prefix(2)
            .map(\.title)
        if !topBooks.isEmpty {
            lines.append("- 书架命中薄弱科讲义: \(topBooks.joined(separator: "、"))")
        }
        if let cs2 = CS2WatchBookingStore.shared.booking {
            lines.append("- 今晚已预约 CS2 比赛: \(cs2.title) (\(cs2.startTimeCST))，请把主要学习排在开赛前收工")
        }
        if let goal = ledger.savingsGoals.first {
            let remYuan = max(0, goal.targetCents - goal.savedCents) / 100
            lines.append("- 进行中存钱心愿: 《\(goal.title)》（距目标还差约¥\(remYuan)，达成学习可激励存入）")
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
enum LocalDetailedBlueprintEngine {
    /// 即使离线/未配置 DeepSeek，也能基于 7 路全系统数据生成同等详细的分时段可执行作战蓝图
    static func generate(store: LocalStore, budgetMinutes: Int, light: Bool) -> DetailedActionBlueprint {
        let deep = TodayDeepIntelligenceEngine.shared
        deep.recompute(store: store)
        let sports = DoSportsStore.shared
        let ledger = PersonalLedgerSummaryStore.shared
        let shelf = BookshelfComicsStore.shared
        let countdown = ExamCountdownStore.shared
        let ranked = SmartTaskRecommender.rank(tasks: store.todayTasks(), store: store, budgetMinutes: budgetMinutes)

        let totalBudget = max(25, light ? min(60, budgetMinutes) : budgetMinutes)
        var cursor = Date()
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        func nextRange(_ mins: Int) -> String {
            let start = fmt.string(from: cursor)
            cursor = cursor.addingTimeInterval(TimeInterval(mins * 60))
            return "\(start)–\(fmt.string(from: cursor))"
        }

        var diagParts: [String] = []
        diagParts.append("当前心流 \(deep.readiness.score) 分（\(deep.readiness.band)）")
        if !deep.weakSubjectKeywords.isEmpty {
            diagParts.append("薄弱靶点：\(deep.weakSubjectKeywords.joined(separator: "/"))")
        }
        if countdown.daysRemaining <= 14 {
            diagParts.append("距\(countdown.examName)仅 \(countdown.daysRemaining) 天")
        }
        if let cs2 = CS2WatchBookingStore.shared.booking {
            diagParts.append("已按预约的 \(cs2.startTimeCST) \(cs2.title) 前移收工")
        }

        var blocks: [DetailedBlueprintBlock] = []
        var remain = totalBudget

        // 块 1：若久坐疲劳或未运动，优先 5 分钟 Do Sports 肩颈唤醒激活心流
        if deep.readiness.suggestStretchBreak || (sports.todayMinutes == 0 && !light && remain >= 35) {
            let m = 5
            remain -= m
            blocks.append(DetailedBlueprintBlock(
                timeRange: nextRange(m),
                minutes: m,
                badge: "激活心流",
                title: "Do Sports · 5 分钟课间肩颈脊柱唤醒",
                steps: ["起身做颈部侧拉 45s + 扩胸沉肩 45s", "活动脊柱与深呼吸 2 分钟，快速提升大脑供氧"],
                verifyRule: "完成 5 分钟打卡，心流就绪度预计 +12 分",
                actionLabel: "立即开练",
                actionKind: .doSports
            ))
        }

        // 块 2：主攻首选任务（带拆解步骤与验收标准）
        if let first = ranked.first {
            let m = min(max(15, first.task.plannedMinutes ?? 35), max(20, remain - 15))
            remain = max(0, remain - m)
            let subj = QuickWeekEngine.subject(for: first.task)
            blocks.append(DetailedBlueprintBlock(
                timeRange: nextRange(m),
                minutes: m,
                badge: "核心主攻",
                title: first.task.name,
                steps: [
                    "前 5 分钟快速通读题干/提纲，圈出关键已知条件（原因：\(first.reason)）",
                    "中间 \(max(8, m - 12)) 分钟闭卷专注推进，不切出看手机",
                    "最后 7 分钟红笔核对答案，把卡壳步骤写成 1 句话总结"
                ],
                verifyRule: "能合上答案口述出最难那一步的突破口，即算真掌握",
                actionLabel: "启动专注计时",
                actionKind: .focus
            ))

            // 块 3：若有命中薄弱科的书架讲义，或给 B 站知识区精讲衔接
            if let matchedBook = shelf.items.first(where: { deep.bookRelevanceScore($0.title) > 0 }), remain >= 15 {
                let bm = min(20, remain)
                remain -= bm
                blocks.append(DetailedBlueprintBlock(
                    timeRange: nextRange(bm),
                    minutes: bm,
                    badge: "资料联动",
                    title: "精读配套讲义《\(matchedBook.title)》",
                    steps: ["直奔对应薄弱考点章节，标记 2 个核心二级结论", "把最有用的一句/公式记入错题或朋友圈复盘"],
                    verifyRule: "整理出至少 1 条可直接套用的解题模板",
                    actionLabel: "打开电子书架",
                    actionKind: .bookshelf
                ))
            } else if remain >= 12 {
                let vm = min(15, remain)
                remain -= vm
                let kw = "\(subj) 高中 压轴 讲解"
                blocks.append(DetailedBlueprintBlock(
                    timeRange: nextRange(vm),
                    minutes: vm,
                    badge: "B站知识双轨",
                    title: "精看 1 节「\(subj)」同类题名师拆解",
                    steps: ["只看核心思路讲解段（自动计入学习吸收时长，不扣娱乐配额）", "边看边暂停复现关键推导"],
                    verifyRule: "看完立刻关掉视频，独立重写一遍核心步骤",
                    actionLabel: "去 B 站搜讲解",
                    actionKind: .biliStudy(kw)
                ))
            }
        }

        // 块 4：第二顺位巩固收尾
        if ranked.count >= 2 && remain >= 15 {
            let second = ranked[1]
            let m = min(second.task.plannedMinutes ?? 25, remain)
            blocks.append(DetailedBlueprintBlock(
                timeRange: nextRange(m),
                minutes: m,
                badge: "稳健收尾",
                title: second.task.name,
                steps: ["按「先易后难」清扫基础分，确保今日核心作业闭环", "完成后在首页勾选打钩"],
                verifyRule: "零遗留收工，释放今晚心安理得的放松时间",
                actionLabel: "去专注收尾",
                actionKind: .focus
            ))
        }

        // 块 5：自律正反馈激励（若存在存钱心愿目标）
        if let goal = ledger.savingsGoals.first {
            blocks.append(DetailedBlueprintBlock(
                timeRange: "收工奖励",
                minutes: 1,
                badge: "自律心愿激励",
                title: "把今天自律省下的 ¥5 / ¥10 存入《\(goal.title)》",
                steps: ["每完成一轮专注即给自己一次正向财务反馈", "跨过阶段里程碑将绽放星芒庆祝动效并缩短预计达成天数"],
                verifyRule: "实时查看心愿达成日期提前",
                actionLabel: "存入心愿目标",
                actionKind: .ledgerDeposit
            ))
        }

        return DetailedActionBlueprint(
            diagnosis: diagParts.joined(separator: " · "),
            blocks: blocks
        )
    }
}
