import Foundation

struct TodayOSTellResult {
    let executionTier: String
    let suggestion: String
    let actionLabel: String
    let targetIntent: String
    let degraded: Bool
}

/// Today OS 3.0 iOS 原生脑中枢客户端：
/// 1. 电脑端 Node 绞杀者核心在线时，优先调用 /api/v3/ai/gateway/tell 共享同一套意图分流与统计
/// 2. 电脑关机或手机离线时，零延迟降级为 iOS 本地确定性规则引擎，确保 100% 离线可用
@MainActor
enum TodayOSBrainClient {
    static func routeTellMe(text: String, sync: SyncEngine, fallbackBudget: Int) async -> TodayOSTellResult {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "直接告诉我你的目标、剩余时间或卡壳科目，例如「今晚只有 90 分钟，有点累，物理先补受力」。",
                actionLabel: "按当前预算开始",
                targetIntent: "planner",
                degraded: false
            )
        }

        if let client = await sync.activeClient(),
           let raw = try? await client.postData(
               path: "api/v3/ai/gateway/tell",
               body: ["text": q, "preferTier": "auto"],
               timeout: 4
           ),
           let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           (obj["ok"] as? Bool) == true {
            let tier = (obj["executionTier"] as? String) ?? "node-core"
            let sug = (obj["suggestion"] as? String) ?? "已为你分流到最适合的行动步骤。"
            let lbl = (obj["actionLabel"] as? String) ?? "立即执行"
            let intent = (obj["intent"] as? String) ?? "planner"
            let deg = (obj["degraded"] as? Bool) ?? false
            return TodayOSTellResult(
                executionTier: "mac/win-core:" + tier,
                suggestion: sug,
                actionLabel: lbl,
                targetIntent: intent,
                degraded: deg
            )
        }

        // 电脑关机或无网：100% 本地确定性分流（0 延迟、不报错）
        return localDeterministicFallback(text: q, fallbackBudget: fallbackBudget)
    }

    private static func localDeterministicFallback(text: String, fallbackBudget: Int) -> TodayOSTellResult {
        let low = text.contains("累") || text.contains("困") || text.contains("熬夜") || text.contains("状态差")
        let subs = ["数学", "物理", "化学", "英语", "语文", "生物", "政治", "历史", "地理"]
        let sub = subs.first(where: { text.contains($0) }) ?? ""

        if text.contains("作文") || text.contains("议论文") || text.contains("读后续写") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: "已离线识别为作文训练：建议直接进入「作文工坊」先跑端侧 0 Token 快评与逐句检查。",
                actionLabel: "进入作文工坊",
                targetIntent: "essay",
                degraded: true
            )
        }
        if text.contains("考卷") || text.contains("试卷") || text.contains("错题") || text.contains("复盘") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: "已离线识别为考卷/错题复盘：建议先拍照记录错题与真实失因，连回电脑 Node 核心后一键生成 18 分钟 A4 靶向短卷。",
                actionLabel: "去错题/复盘",
                targetIntent: "exam_review",
                degraded: true
            )
        }
        if text.contains("专注") || text.contains("番茄") || text.contains("计时") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: low
                    ? "检测到偏累状态：建议先启动 5–15 分钟轻量专注，完成后立刻结算小鱼干。"
                    : "建议启动 25 分钟专注番茄，按当前预算 \(fallbackBudget) 分钟稳步推进。",
                actionLabel: "开始专注",
                targetIntent: "focus",
                degraded: true
            )
        }

        var parts: [String] = []
        if !sub.isEmpty { parts.append("优先聚焦【\(sub)】") }
        if low { parts.append("已切换低精力护航建议，只留 1 项核心保底任务") }
        else { parts.append("建议控制在 \(fallbackBudget) 分钟预算内完成核心任务") }
        return TodayOSTellResult(
            executionTier: "ios-local-offline",
            suggestion: parts.joined(separator: "，") + "（电脑端离线，已由 iOS 本地规则即时分流）。",
            actionLabel: "查看今日核心清单",
            targetIntent: "planner",
            degraded: true
        )
    }
}
