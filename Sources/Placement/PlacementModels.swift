import Foundation
import UIKit

// MARK: - 成绩档案
//
// 主路径是「填分数」，可选「卷子图片 + 总分」。不做题测评。
// 数据存主存档 `ios.placement`，同时按账号镜像到服务端。

struct PlacementImage: Codable, Equatable {
    var mime: String = "image/jpeg"
    var bytes: Int = 0
    var data: String?
    var dropped: Bool = false

    var uiImage: UIImage? {
        guard let data, let raw = Data(base64Encoded: data) else { return nil }
        return UIImage(data: raw)
    }
}

struct PlacementRecord: Codable, Identifiable, Equatable {
    var id: String
    var subject: String
    var subjectCode: String
    var score: Double
    var fullScore: Double
    var examName: String = ""
    var examDate: String = ""
    var source: String = "manual"        // manual / paper
    var image: PlacementImage?
    var createdAt: String = ""
    var updatedAt: String = ""
    var syncState: String = "pending"    // synced / pending / failed

    var ratio: Double {
        fullScore > 0 ? min(1, max(0, score / fullScore)) : 0
    }

    /// 排序用：优先考试日期，其次录入时间。
    var sortKey: String {
        if !examDate.isEmpty { return examDate }
        return String(createdAt.prefix(10))
    }
}

struct PlacementDocument: Codable, Equatable {
    var version: Int = 1
    var records: [PlacementRecord] = []
    var onboardedAt: String = ""
    var lastPromptAt: String = ""
    var snoozeUntil: String = ""
    var serverUpdatedAt: String = ""
}

enum PlacementDefaults {
    static func fullScore(for subject: String) -> Double {
        switch subject {
        case "语文", "数学", "英语": return 150
        default: return 100
        }
    }

    static func validSubject(_ subject: String) -> Bool {
        KnowledgeSubject(rawValue: subject) != nil
    }
}

// MARK: - 图片压缩

enum PlacementImageTool {
    static let maxBytes = 300 * 1024

    /// 长边压到 1280 内，质量从 0.6 逐级降到 0.3，保证单张 ≤300KB。
    static func compress(_ image: UIImage,
                         maxEdge: CGFloat = 1280,
                         limitBytes: Int = maxBytes) -> PlacementImage? {
        let resized = resize(image, maxEdge: maxEdge)
        for quality in stride(from: 0.60, through: 0.30, by: -0.05) {
            guard let data = resized.jpegData(compressionQuality: CGFloat(quality)) else { continue }
            if data.count <= limitBytes {
                return PlacementImage(mime: "image/jpeg", bytes: data.count,
                                      data: data.base64EncodedString(), dropped: false)
            }
        }
        // 兜底也绝不超过 300KB，否则宁可提示换图。
        guard let data = resized.jpegData(compressionQuality: 0.25) else { return nil }
        guard data.count <= limitBytes else { return nil }
        return PlacementImage(mime: "image/jpeg", bytes: data.count,
                              data: data.base64EncodedString(), dropped: false)
    }

    private static func resize(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return image }
        let scale = maxEdge / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
