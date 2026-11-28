import Foundation

enum LocalBackupKind: String, Codable, CaseIterable {
    case auto
    case manual
    case beforeExam
    case beforeRestore
    case beforeSync

    var title: String {
        switch self {
        case .auto: return "每日自动"
        case .manual: return "手动快照"
        case .beforeExam: return "考前快照"
        case .beforeRestore: return "恢复前留档"
        case .beforeSync: return "同步前留档"
        }
    }

    var icon: String {
        switch self {
        case .auto: return "clock.arrow.circlepath"
        case .manual: return "bookmark"
        case .beforeExam: return "pencil.and.list.clipboard"
        case .beforeRestore: return "arrow.uturn.backward"
        case .beforeSync: return "arrow.triangle.2.circlepath"
        }
    }
}

struct LocalBackupMeta: Codable, Identifiable, Equatable {
    var id: String
    var createdAt: Date
    var note: String
    var kind: LocalBackupKind
    var bytes: Int
    var rev: Int
    var taskCount: Int
    var mistakeCount: Int

    var sizeText: String {
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576) }
        if bytes >= 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return "\(bytes) B"
    }

    var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: createdAt)
    }

    var dayText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: createdAt)
    }
}