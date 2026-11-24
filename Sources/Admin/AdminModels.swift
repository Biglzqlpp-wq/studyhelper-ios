import Foundation

// 管理员接口的数据模型。
// 服务端失败统一是 HTTP 200 + `{ok:false,code,error}`，
// 所以所有响应都允许只有 ok/error 两个字段。

struct AdminStatus: Decodable {
    let ok: Bool
    let admin: Bool?
    let user: String?
    let modules: [String]?
    let error: String?
}

struct AdminActionResult: Decodable {
    let ok: Bool
    let error: String?
    let message: String?
    let removed: String?
    let count: Int?
    let applied: Int?
    let skipped: [String]?
    let mode: String?
    let removedFiles: Int?
    let freedBytes: Int64?
    let sharesRemoved: Int?
}

struct AdminMember: Decodable, Identifiable {
    let user: String
    let role: String?
    let temp: Bool?
    let createdAt: String?
    let expiresAt: String?
    let isAdmin: Bool?

    var id: String { user }
}

struct AdminMembersResponse: Decodable {
    let ok: Bool
    let total: Int?
    let members: [AdminMember]?
    let error: String?
}

struct AdminTempCleanResult: Decodable {
    let ok: Bool
    let error: String?
    let removed: [String]?
    let count: Int?
}

struct AdminDriveUser: Decodable, Identifiable {
    let user: String
    let bytes: Int64
    let files: Int

    var id: String { user }
}

struct AdminDriveUsage: Decodable {
    let ok: Bool
    let error: String?
    let totalBytes: Int64?
    let totalFiles: Int?
    let users: [AdminDriveUser]?
    let tmpBytes: Int64?
    let tmpFiles: Int?
    let orphanBytes: Int64?
    let orphanFiles: Int?
    let expiredShares: Int?
}

struct AdminDriveCleanResult: Decodable {
    let ok: Bool
    let error: String?
    let mode: String?
    let removedFiles: Int?
    let freedBytes: Int64?
    let sharesRemoved: Int?
}

struct AdminContentDataset: Decodable, Identifiable {
    let id: String
    let kind: String?
    let group: String?
    let title: String?
    let version: String?
    let count: Int?
    let bytes: Int64?
}

struct AdminContentStatus: Decodable {
    let ok: Bool
    let error: String?
    let generatedAt: String?
    let publishedAt: String?
    let manifestVersion: String?
    let datasets: [AdminContentDataset]?
}

struct AdminChangelogResponse: Decodable {
    let ok: Bool
    let error: String?
    let count: Int?
    let entries: [ChangelogEntry]?
}

struct AdminChangelogAppendResult: Decodable {
    let ok: Bool
    let error: String?
    let version: String?
    let count: Int?
}

struct AdminExamImportResult: Decodable {
    let ok: Bool
    let error: String?
    let parsed: Int?
    let added: Int?
    let bankCount: Int?
    let targetUser: String?
}

struct AdminIntakeItem: Decodable, Identifiable {
    let id: String
    let title: String?
    let status: String?
    let kind: String?
    let subject: String?
    let pointName: String?
    let source: String?
    let defaultDecision: String?
    let aiLegacy: Bool?
}

struct AdminIntakeListResponse: Decodable {
    let ok: Bool
    let error: String?
    let total: Int?
    let items: [AdminIntakeItem]?
}

struct InviteCodeRow: Decodable, Identifiable {
    let code: String
    let createdAt: String?
    let createdBy: String?
    let maxUses: Int?
    let usedCount: Int?
    let remaining: Int?
    let usedBy: [String]?
    let usedAt: String?
    let expiresAt: String?
    let revoked: Bool?
    let revokedAt: String?
    let note: String?
    let status: String?

    var id: String { code }

    var statusLabel: String {
        switch status ?? "" {
        case "ok": return "可用"
        case "used_up": return "已用完"
        case "revoked": return "已吊销"
        case "expired": return "已过期"
        default: return status ?? "未知"
        }
    }

    var expiryLabel: String {
        let expires = (expiresAt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return expires.isEmpty ? "永久有效" : expires
    }
}

struct InviteSummary: Decodable {
    let total: Int?
    let unused: Int?
    let used: Int?
    let revoked: Int?
    let expired: Int?
}

struct InviteListResult: Decodable {
    let ok: Bool
    let error: String?
    let rows: [InviteCodeRow]?
    let summary: InviteSummary?
}

struct InviteCreateResult: Decodable {
    let ok: Bool
    let error: String?
    let code: String?
    let codes: [InviteCodeRow]?
}

/// 统一的格式化：字节数转人类可读。
enum AdminFormat {
    static func bytes(_ value: Int64?) -> String {
        let n = Double(value ?? 0)
        if n < 1024 { return "\(Int(n)) B" }
        if n < 1024 * 1024 { return String(format: "%.1f KB", n / 1024) }
        if n < 1024 * 1024 * 1024 { return String(format: "%.1f MB", n / 1024 / 1024) }
        return String(format: "%.2f GB", n / 1024 / 1024 / 1024)
    }

    static func time(_ text: String?) -> String {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "—" : t
    }
}
