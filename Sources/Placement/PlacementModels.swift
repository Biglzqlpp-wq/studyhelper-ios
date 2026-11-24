import Foundation
import UIKit

// MARK: - 成绩档案
//
// 主路径是「填分数」，可选「卷子图片 + 总分」。不做题测评。
// 数据存主存档 `ios.placement`，同时按账号镜像到服务端。
// 卷子原图不压缩、不进 JSON：本机按文件存，JSON 只留文件名与体积等引用信息。

struct PlacementImage: Codable, Equatable {
    var mime: String = "image/jpeg"
    var bytes: Int = 0
    /// 本机文件名（相对 PlacementImages/<space>/）；空表示本机没有原图。
    var fileName: String = ""
    /// 旧版本留下的「该条不再保留图片」标记。
    var dropped: Bool = false
    /// 原图还没传上服务端时为 true，同步成功后清零。
    var pendingUpload: Bool = false
    /// 服务端这张图最后一次写入的时间，用来判断别的设备是否换过图。
    var remoteUpdatedAt: String = ""
    /// 仅用于把旧存档里的 base64 迁移成文件，不参与编码。
    var legacyData: String? = nil

    enum CodingKeys: String, CodingKey {
        case mime, bytes, fileName, dropped, pendingUpload, remoteUpdatedAt, data
    }

    init(mime: String = "image/jpeg", bytes: Int = 0, fileName: String = "",
         dropped: Bool = false, pendingUpload: Bool = false,
         remoteUpdatedAt: String = "", legacyData: String? = nil) {
        self.mime = mime
        self.bytes = bytes
        self.fileName = fileName
        self.dropped = dropped
        self.pendingUpload = pendingUpload
        self.remoteUpdatedAt = remoteUpdatedAt
        self.legacyData = legacyData
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mime = (try? c.decode(String.self, forKey: .mime)) ?? "image/jpeg"
        bytes = (try? c.decode(Int.self, forKey: .bytes)) ?? 0
        fileName = (try? c.decode(String.self, forKey: .fileName)) ?? ""
        dropped = (try? c.decode(Bool.self, forKey: .dropped)) ?? false
        pendingUpload = (try? c.decode(Bool.self, forKey: .pendingUpload)) ?? false
        remoteUpdatedAt = (try? c.decode(String.self, forKey: .remoteUpdatedAt)) ?? ""
        legacyData = try? c.decodeIfPresent(String.self, forKey: .data)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(mime, forKey: .mime)
        try c.encode(bytes, forKey: .bytes)
        try c.encode(fileName, forKey: .fileName)
        try c.encode(dropped, forKey: .dropped)
        try c.encode(pendingUpload, forKey: .pendingUpload)
        try c.encode(remoteUpdatedAt, forKey: .remoteUpdatedAt)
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
    /// 用户在编辑时明确删掉了卷子图；同步时让服务端一起删。
    var imageRemoved: Bool? = nil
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

// MARK: - 卷子原图（本地文件）

/// 卷子原图按文件存放，不写进主存档 JSON：
/// `Application Support/PlacementImages/<space>/<recordID>.img`。
enum PlacementFileStore {
    static func directory(space: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let safe = space.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let name = safe.isEmpty ? "local" : String(safe.prefix(60))
        return base
            .appendingPathComponent("PlacementImages", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    static func fileName(for id: String) -> String {
        "\(id).img"
    }

    /// 写入原图（覆盖同名文件），返回文件名。
    @discardableResult
    static func save(_ data: Data, id: String, space: String) -> String? {
        let dir = directory(space: space)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = fileName(for: id)
            try data.write(to: dir.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    static func load(_ fileName: String, space: String) -> Data? {
        guard !fileName.isEmpty else { return nil }
        let url = directory(space: space).appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    static func remove(_ fileName: String, space: String) {
        guard !fileName.isEmpty else { return }
        let url = directory(space: space).appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    /// 清掉某条记录可能残留的所有图片文件。
    static func removeAll(id: String, space: String) {
        remove(fileName(for: id), space: space)
    }

    /// 根据文件头判断图片类型，服务端与界面都用它。
    static func mime(of data: Data) -> String {
        let head = [UInt8](data.prefix(16))
        func has(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
            guard head.count >= offset + bytes.count else { return false }
            return Array(head[offset..<(offset + bytes.count)]) == bytes
        }
        if head.count >= 3, head[0] == 0xFF, head[1] == 0xD8, head[2] == 0xFF { return "image/jpeg" }
        if head.count >= 8, head[0] == 0x89, head[1] == 0x50, head[2] == 0x4E, head[3] == 0x47 { return "image/png" }
        if head.count >= 12, has([0x52, 0x49, 0x46, 0x46]), has([0x57, 0x45, 0x42, 0x50], at: 8) { return "image/webp" }
        if head.count >= 12, has([0x66, 0x74, 0x79, 0x70], at: 4) {
            if has([0x68, 0x65, 0x69, 0x63], at: 8) || has([0x68, 0x65, 0x69, 0x78], at: 8)
                || has([0x6D, 0x69, 0x66, 0x31], at: 8) { return "image/heic" }
        }
        if head.count >= 6, has([0x47, 0x49, 0x46, 0x38]) { return "image/gif" }
        return "image/jpeg"
    }
}
