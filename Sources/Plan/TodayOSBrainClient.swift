import Foundation

struct TodayOSTellResult {
    let executionTier: String
    let suggestion: String
    let actionLabel: String
    let targetIntent: String
    let searchQuery: String
    let degraded: Bool
}

/// Today OS 3.0 iOS 原生脑中枢客户端：
/// 1. `?关键词` / `搜 关键词` 零延迟路由到统一双源秒搜
/// 2. 仅当用户确认通过电脑端分析时调用 /api/v3/ai/gateway/tell 共享同一套意图分流与统计
/// 3. 电脑关机或手机离线时，零延迟降级为 iOS 本地确定性规则引擎，确保 100% 离线可用
@MainActor
enum TodayOSBrainClient {
    static func routeTellMe(text: String, sync: SyncEngine, fallbackBudget: Int, confirmedRemote: Bool = false) async -> TodayOSTellResult {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "输入目标、困境，或用「?关键词」搜公式/错题，例如「?柯西不等式」「今晚只有 60 分钟，有点累」。",
                actionLabel: "打开全局秒搜",
                targetIntent: "search",
                searchQuery: "",
                degraded: false
            )
        }

        // 秒搜快捷语法：?关键词 / ？关键词 / 搜 关键词
        if q.hasPrefix("?") || q.hasPrefix("？") || q.hasPrefix("搜 ") || q.hasPrefix("搜索 ") {
            let clean = q
                .replacingOccurrences(of: "^[?？]|^搜索\\s*|^搜\\s+", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return TodayOSTellResult(
                executionTier: "ios-search",
                suggestion: clean.isEmpty ? "已切入统一学习库与端侧 E2EE 秒搜。" : "将同时检索学习库与本机已解锁私密笔记：「\(clean)」。",
                actionLabel: clean.isEmpty ? "打开秒搜" : "立即搜「\(clean)」",
                targetIntent: "search",
                searchQuery: clean,
                degraded: false
            )
        }

        if confirmedRemote, let client = await sync.activeClient(),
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
                executionTier: "pc-core:" + tier,
                suggestion: sug,
                actionLabel: lbl,
                targetIntent: intent,
                searchQuery: "",
                degraded: deg
            )
        }

        return localDeterministicFallback(text: q, fallbackBudget: fallbackBudget)
    }

    private static func localDeterministicFallback(text: String, fallbackBudget: Int) -> TodayOSTellResult {
        let low = text.contains("累") || text.contains("困") || text.contains("熬夜") || text.contains("状态差") || text.contains("烦") || text.contains("崩溃") || text.contains("考砸")
        let subs = ["数学", "物理", "化学", "英语", "语文", "生物", "政治", "历史", "地理"]
        let sub = subs.first(where: { text.contains($0) }) ?? ""

        if text.contains("急救") || text.contains("进考场") || text.contains("马上考") {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "已为你备好「考前 10 分钟口袋急救屏」：只看高频失因警钟与核心公式，不刷题不焦虑。",
                actionLabel: "打开考前急救屏",
                targetIntent: "emergency",
                searchQuery: "",
                degraded: false
            )
        }
        if text.contains("传电脑") || text.contains("高拍") || text.contains("拍卷") {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "已切入手机无线高清高拍仪，连拍找边后直推电脑端复盘与收件箱。",
                actionLabel: "打开无线高拍仪",
                targetIntent: "wireless_scan",
                searchQuery: "",
                degraded: false
            )
        }
        if text.contains("呼吸") || text.contains("烦") || text.contains("崩溃") || text.contains("考砸") {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "先不用硬撑：闭眼握住手机做 60 秒 4-6 触觉呼吸，稳住心率再决定做 5 分钟还是休息。",
                actionLabel: "开始 60 秒呼吸减压",
                targetIntent: "breath",
                searchQuery: "",
                degraded: false
            )
        }
        if text.contains("记一下") || text.contains("备忘") || text.contains("灵感") || text.contains("收件箱") {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "先 1 秒扔进闪电收件箱，晚上再统一确认转任务、错题或笔记（可撤销）。",
                actionLabel: "打开闪电收件箱",
                targetIntent: "inbox",
                searchQuery: "",
                degraded: false
            )
        }
        if text.contains("模拟考") || text.contains("限时") || text.contains("纸笔考") {
            return TodayOSTellResult(
                executionTier: "ios-local",
                suggestion: "已识别为纸笔考场训练：支持静默双震分段提醒与真实交卷复盘，绝不捏造逐题耗时。",
                actionLabel: "进入纸笔考场",
                targetIntent: "paper_sim",
                searchQuery: "",
                degraded: false
            )
        }
        if text.contains("作文") || text.contains("议论文") || text.contains("读后续写") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: "已识别为作文训练：建议直接进入「作文工坊」先跑端侧 0 Token 快评与逐句检查。",
                actionLabel: "进入作文工坊",
                targetIntent: "essay",
                searchQuery: "",
                degraded: true
            )
        }
        if text.contains("考卷") || text.contains("试卷") || text.contains("错题") || text.contains("复盘") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: "已识别为考卷/错题复盘：支持拍卷三份留档、多维标因，一键生成 18 分钟 A4 靶向短卷与 AirPrint 打印。",
                actionLabel: "进入考后四步复盘",
                targetIntent: "exam_review",
                searchQuery: "",
                degraded: true
            )
        }
        if text.contains("专注") || text.contains("番茄") || text.contains("计时") || text.contains("扣桌") {
            return TodayOSTellResult(
                executionTier: "ios-local-offline",
                suggestion: low
                    ? "检测到偏累状态：建议先开启 5 分钟「扣桌即学」轻量专注，完成后随时可歇。"
                    : "建议开启「扣桌纸笔专注」（手机朝下自动计时、桌宠静音），按 \(fallbackBudget) 分钟预算稳步推进。",
                actionLabel: "开启扣桌专注",
                targetIntent: "focus",
                searchQuery: "",
                degraded: true
            )
        }

        var parts: [String] = []
        if !sub.isEmpty { parts.append("优先聚焦【\(sub)】") }
        if low { parts.append("已建议切入低精力护航，只留 1 项核心保底任务并顺延其余") }
        else { parts.append("建议控制在 \(fallbackBudget) 分钟预算内完成锁定任务") }
        return TodayOSTellResult(
            executionTier: "ios-local-offline",
            suggestion: parts.joined(separator: "，") + "（电脑端离线，已由 iOS 本地规则即时分流）。",
            actionLabel: "查看今日核心清单",
            targetIntent: "planner",
            searchQuery: "",
            degraded: true
        )
    }
}
