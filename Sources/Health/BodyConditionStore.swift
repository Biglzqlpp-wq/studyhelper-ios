import Foundation
import SwiftUI

extension Notification.Name {
    static let bodyConditionDidUpdate = Notification.Name("todayos.bodyConditionDidUpdate")
    static let momentsDidUpdate = Notification.Name("todayos.momentsDidUpdate")
}

// MARK: - 身体状况与健康状态记录模型（支持三端联动：健康页 → 朋友圈 → 数据分析页）

enum BodyStatusKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case energetic = "精力充沛"
    case steady    = "状态平稳"
    case tired     = "略微疲惫"
    case sleepy    = "睡眠不足"
    case unwell    = "身体不适"
    case recovered = "运动恢复"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .energetic: return "bolt.heart.fill"
        case .steady:    return "checkmark.seal.fill"
        case .tired:     return "battery.50percent"
        case .sleepy:    return "moon.zzz.fill"
        case .unwell:    return "cross.case.fill"
        case .recovered: return "figure.run"
        }
    }

    var accentColor: Color {
        switch self {
        case .energetic: return DS.Palette.success
        case .steady:    return DS.Palette.cold
        case .tired:     return DS.Palette.warning
        case .sleepy:    return Color(hex: 0xE67E5B)
        case .unwell:    return DS.Palette.danger
        case .recovered: return Color(hex: 0x4ECDC4)
        }
    }

    var defaultEnergy: Int {
        switch self {
        case .energetic: return 9
        case .steady:    return 7
        case .tired:     return 5
        case .sleepy:    return 4
        case .unwell:    return 3
        case .recovered: return 8
        }
    }
}

struct BodyConditionEntry: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let dayKey: String      // yyyy-MM-dd
    let createdAt: String   // ISO8601
    let status: BodyStatusKind
    let energyLevel: Int    // 1...10
    let sleepHours: Double? // 可选记录睡眠小时
    let symptoms: [String]  // 可选体感标签
    let note: String
    let syncedToMoments: Bool
}

@MainActor
final class BodyConditionStore: ObservableObject {
    static let shared = BodyConditionStore()
    static let symptomPresets: [String] = [
        "头脑清醒", "眼疲劳", "肩颈酸痛", "头痛", "困倦", "喉咙干", "感冒发烧", "运动出汗", "情绪稳定"
    ]

    @Published private(set) var entries: [BodyConditionEntry] = []
    private var currentSpace: String = ""

    private init() {}

    func activate(spaceID: String) {
        let key = spaceID.isEmpty ? "default" : spaceID
        guard key != currentSpace || entries.isEmpty else { return }
        currentSpace = key
        load()
    }

    func record(
        spaceID: String,
        authorName: String,
        status: BodyStatusKind,
        energyLevel: Int,
        sleepHours: Double?,
        symptoms: [String],
        note: String,
        syncToMoments: Bool = true
    ) {
        activate(spaceID: spaceID)
        let now = Date()
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"
        let iso = ISO8601DateFormatter().string(from: now)
        let clampedEnergy = min(10, max(1, energyLevel))

        let entry = BodyConditionEntry(
            id: "body-" + UUID().uuidString.prefix(10),
            dayKey: dayFmt.string(from: now),
            createdAt: iso,
            status: status,
            energyLevel: clampedEnergy,
            sleepHours: sleepHours,
            symptoms: symptoms,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            syncedToMoments: syncToMoments
        )

        entries.insert(entry, at: 0)
        if entries.count > 120 {
            entries = Array(entries.prefix(120))
        }
        save()
        NotificationCenter.default.post(name: .bodyConditionDidUpdate, object: nil)

        // 自动同步到重构后的「我的 / 朋友圈」动态流
        if syncToMoments {
            var parts: [String] = ["【身体状态】\(status.rawValue) · 精力 \(clampedEnergy)/10"]
            if let sh = sleepHours, sh > 0 {
                parts.append(String(format: "睡眠 %.1f 小时", sh))
            }
            if !symptoms.isEmpty {
                parts.append("体感：" + symptoms.joined(separator: "、"))
            }
            if !entry.note.isEmpty {
                parts.append(entry.note)
            }
            let post = MomentPost(
                id: "m-health-" + UUID().uuidString.prefix(8),
                author: authorName.isEmpty ? "Today OS 用户" : authorName,
                tag: "身体状态",
                text: parts.joined(separator: "\n"),
                images: [],
                starred: false,
                createdAt: iso,
                updatedAt: iso
            )
            MomentsStore.shared.appendPost(post, spaceID: spaceID)
        }
    }

    func remove(id: String) {
        entries.removeAll { $0.id == id }
        save()
        NotificationCenter.default.post(name: .bodyConditionDidUpdate, object: nil)
    }

    // MARK: - 供数据页（DataPage）与本地推荐算法消费的健康分析指标

    var latestEntry: BodyConditionEntry? { entries.first }

    var recent7Entries: [BodyConditionEntry] {
        Array(entries.prefix(7))
    }

    var averageEnergy7d: Double {
        let slice = recent7Entries
        guard !slice.isEmpty else { return 0 }
        return Double(slice.reduce(0) { $0 + $1.energyLevel }) / Double(slice.count)
    }

    var averageSleep7d: Double {
        let valid = recent7Entries.compactMap(\.sleepHours).filter { $0 > 0 }
        guard !valid.isEmpty else { return 0 }
        return valid.reduce(0, +) / Double(valid.count)
    }

    var statusDistribution: [(status: BodyStatusKind, count: Int, ratio: Double)] {
        let slice = Array(entries.prefix(14))
        guard !slice.isEmpty else { return [] }
        let grouped = Dictionary(grouping: slice, by: \.status)
        let total = Double(slice.count)
        return BodyStatusKind.allCases.compactMap { st in
            let cnt = grouped[st]?.count ?? 0
            guard cnt > 0 else { return nil }
            return (st, cnt, Double(cnt) / total)
        }.sorted { $0.count > $1.count }
    }

    /// 供本地任务推荐算法读取的今日身体负荷系数（0.65 ~ 1.15）
    var recommendationEnergyFactor: Double {
        guard let latest = entries.first else { return 1.0 }
        switch latest.status {
        case .energetic, .recovered:
            return latest.energyLevel >= 8 ? 1.15 : 1.05
        case .steady:
            return 1.0
        case .tired:
            return 0.82
        case .sleepy:
            return 0.75
        case .unwell:
            return 0.65
        }
    }

    var healthInsight: String {
        guard !entries.isEmpty else {
            return "记录今日身体状态后，这里将自动生成精力趋势与学习负荷匹配建议。"
        }
        let avgE = averageEnergy7d
        let unwellCount = recent7Entries.filter { $0.status == .unwell || $0.status == .sleepy }.count
        if unwellCount >= 2 || avgE < 5.0 {
            return "近期身体偏疲惫（均精力 \(String(format: "%.1f", avgE))/10），系统已自动降低高压整卷推荐权重，建议优先做 15 分钟轻任务并保证今晚 7.5h+ 睡眠。"
        } else if avgE >= 7.5 {
            return "近期体能与精力处于高谷状态（均精力 \(String(format: "%.1f", avgE))/10），适合攻克数理压轴题与限时套卷冲刺。"
        } else {
            return "近期身体状态平稳（均精力 \(String(format: "%.1f", avgE))/10），保持日常番茄钟节奏，注意眼部与肩颈定时放松。"
        }
    }

    private var storageKey: String { "todayos.body.health.v1.\(currentSpace)" }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([BodyConditionEntry].self, from: data) else {
            entries = []
            return
        }
        entries = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
