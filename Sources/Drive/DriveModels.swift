import Foundation

// MARK: - 云盘模型
// 对应服务端 /api/drive/* 的返回。字段一律做容错：
// 未知 kind 降级为 file，数字兼容整数/浮点，缺字段不抛错。

enum DriveKind: String, CaseIterable, Identifiable, Equatable {
    case text, image, video, pdf, audio, file

    var id: String { rawValue }

    var label: String {
        switch self {
        case .text: return "文本"
        case .image: return "图片"
        case .video: return "视频"
        case .pdf: return "PDF"
        case .audio: return "音频"
        case .file: return "文件"
        }
    }

    var icon: String {
        switch self {
        case .text: return "doc.plaintext"
        case .image: return "photo"
        case .video: return "play.rectangle"
        case .pdf: return "doc.richtext"
        case .audio: return "waveform"
        case .file: return "doc"
        }
    }
}

extension DriveKind: Decodable {
    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = DriveKind(rawValue: raw.lowercased()) ?? .file
    }
}

/// 云盘里的一个文件。
struct DriveFile: Identifiable, Equatable {
    let id: String
    let name: String
    let size: Int64
    let mime: String?
    let kind: DriveKind
    let folderId: String
    let createdAt: String?
    let updatedAt: String?

    var sizeText: String { DriveFormat.bytes(size) }

    var timeText: String { DriveFormat.time(updatedAt ?? createdAt) }

    var sortDate: Date {
        DriveFormat.date(updatedAt) ?? DriveFormat.date(createdAt) ?? .distantPast
    }
}

extension DriveFile: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, name, size, mime, kind, folderId, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名文件"
        size = DriveDecode.int64(c, .size)
        mime = try? c.decodeIfPresent(String.self, forKey: .mime)
        kind = (try? c.decodeIfPresent(DriveKind.self, forKey: .kind)) ?? .file
        folderId = (try? c.decodeIfPresent(String.self, forKey: .folderId)) ?? ""
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
    }
}

/// 云盘文件夹。totalFiles / totalFolders 是递归统计，用于删除前二次确认。
struct DriveFolder: Identifiable, Equatable {
    let id: String
    let name: String
    let parentId: String
    let createdAt: String?
    let updatedAt: String?
    let fileCount: Int
    let totalFiles: Int
    let totalFolders: Int

    var hasContent: Bool { totalFiles > 0 || totalFolders > 0 }

    var summaryText: String {
        var bits: [String] = []
        if fileCount > 0 { bits.append("\(fileCount) 个文件") }
        if totalFolders > 0 { bits.append("\(totalFolders) 个子文件夹") }
        return bits.isEmpty ? "空文件夹" : bits.joined(separator: " · ")
    }
}

extension DriveFolder: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, name, parentId, createdAt, updatedAt, fileCount, totalFiles, totalFolders
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名文件夹"
        parentId = (try? c.decodeIfPresent(String.self, forKey: .parentId)) ?? ""
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        fileCount = DriveDecode.int(c, .fileCount)
        totalFiles = DriveDecode.int(c, .totalFiles)
        totalFolders = DriveDecode.int(c, .totalFolders)
    }
}

/// 面包屑的一节：根目录的 id 为空字符串。
struct DriveBreadcrumb: Identifiable, Equatable {
    let id: String
    let name: String
}

extension DriveBreadcrumb: Decodable {
    private enum CodingKeys: String, CodingKey { case id, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "根目录"
    }
}

/// 一条分享记录（来自 /list 的 shares）。
struct DriveShare: Identifiable, Equatable {
    let id: String
    let fileId: String
    let name: String
    let expiresTs: Int
    let expiresAt: String?
    let createdAt: String?
    let views: Int
    let url: String

    var isExpired: Bool {
        expiresTs > 0 && Date(timeIntervalSince1970: TimeInterval(expiresTs)) < Date()
    }

    var expiresLabel: String {
        if expiresTs > 0 {
            return DriveFormat.dateTime(Date(timeIntervalSince1970: TimeInterval(expiresTs)))
        }
        if let expiresAt, let date = DriveFormat.date(expiresAt) {
            return DriveFormat.dateTime(date)
        }
        return "永久有效"
    }
}

extension DriveShare: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, fileId, name, expiresTs, expiresAt, createdAt, views, url
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        fileId = (try? c.decodeIfPresent(String.self, forKey: .fileId)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名文件"
        expiresTs = DriveDecode.int(c, .expiresTs)
        expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        views = DriveDecode.int(c, .views)
        url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
    }
}

struct DriveListResponse: Decodable {
    let ok: Bool
    let files: [DriveFile]
    let folders: [DriveFolder]
    let breadcrumb: [DriveBreadcrumb]
    let folderId: String
    let parentId: String
    let totalFiles: Int
    let usedBytes: Int64
    let quotaBytes: Int64
    let maxUploadBytes: Int64
    let chunkBytes: Int
    let shares: [DriveShare]
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, files, folders, breadcrumb, folderId, parentId, totalFiles
        case usedBytes, quotaBytes, maxUploadBytes, chunkBytes, shares, code, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        files = (try? c.decodeIfPresent([DriveFile].self, forKey: .files)) ?? []
        folders = (try? c.decodeIfPresent([DriveFolder].self, forKey: .folders)) ?? []
        breadcrumb = (try? c.decodeIfPresent([DriveBreadcrumb].self, forKey: .breadcrumb)) ?? []
        folderId = (try? c.decodeIfPresent(String.self, forKey: .folderId)) ?? ""
        parentId = (try? c.decodeIfPresent(String.self, forKey: .parentId)) ?? ""
        totalFiles = DriveDecode.int(c, .totalFiles)
        usedBytes = DriveDecode.int64(c, .usedBytes)
        quotaBytes = DriveDecode.int64(c, .quotaBytes)
        maxUploadBytes = DriveDecode.int64(c, .maxUploadBytes)
        chunkBytes = DriveDecode.int(c, .chunkBytes)
        shares = (try? c.decodeIfPresent([DriveShare].self, forKey: .shares)) ?? []
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// 全部文件夹的扁平列表，用于移动文件时选目标。
struct DriveFoldersResponse: Decodable {
    let ok: Bool
    let folders: [DriveFolder]
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, folders, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        folders = (try? c.decodeIfPresent([DriveFolder].self, forKey: .folders)) ?? []
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// 新建 / 重命名文件夹的返回。
struct DriveFolderResponse: Decodable {
    let ok: Bool
    let folder: DriveFolder?
    let name: String?
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, folder, name, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        folder = try? c.decodeIfPresent(DriveFolder.self, forKey: .folder)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DriveUploadInit: Decodable {
    let ok: Bool
    let uploadId: String?
    let chunkBytes: Int
    let chunks: Int
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, uploadId, chunkBytes, chunks, code, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        uploadId = try? c.decodeIfPresent(String.self, forKey: .uploadId)
        chunkBytes = DriveDecode.int(c, .chunkBytes)
        chunks = DriveDecode.int(c, .chunks)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DriveChunkResult: Decodable {
    let ok: Bool
    let received: Int
    let nextIndex: Int
    let chunks: Int
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, received, nextIndex, chunks, code, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        received = DriveDecode.int(c, .received)
        nextIndex = DriveDecode.int(c, .nextIndex)
        chunks = DriveDecode.int(c, .chunks)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DriveFinishResult: Decodable {
    let ok: Bool
    let file: DriveFile?
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, file, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        file = try? c.decodeIfPresent(DriveFile.self, forKey: .file)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DriveTextContent: Decodable {
    let ok: Bool
    let name: String
    let encoding: String?
    let truncated: Bool
    let text: String
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, name, encoding, truncated, text, code, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "文本"
        encoding = try? c.decodeIfPresent(String.self, forKey: .encoding)
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// rename / delete / abort 这类只需要 ok 的返回。
struct DriveSimpleResponse: Decodable {
    let ok: Bool
    let name: String?
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, name, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// 生成分享链接的返回。
struct DriveShareResponse: Decodable {
    let ok: Bool
    let id: String?
    let url: String?
    let expiresAt: String?
    let expiresTs: Int
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, id, url, expiresAt, expiresTs, code, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
        expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        expiresTs = DriveDecode.int(c, .expiresTs)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

// MARK: - 类型筛选

enum DriveFilter: String, CaseIterable, Identifiable, Equatable {
    case all, text, image, video, pdf, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .text: return "文本"
        case .image: return "图片"
        case .video: return "视频"
        case .pdf: return "PDF"
        case .other: return "其他"
        }
    }

    func matches(_ file: DriveFile) -> Bool {
        switch self {
        case .all: return true
        case .text: return file.kind == .text
        case .image: return file.kind == .image
        case .video: return file.kind == .video
        case .pdf: return file.kind == .pdf
        case .other: return file.kind == .audio || file.kind == .file
        }
    }
}

/// 上传前校验用到的服务端限制。
struct DriveLimits: Equatable {
    var usedBytes: Int64
    var quotaBytes: Int64
    var maxUploadBytes: Int64
    var pendingBytes: Int64 = 0
}

// MARK: - 展示格式

enum DriveFormat {
    /// 统一按 1024 进制显示（KB/MB/GB），与网页、服务端口径一致。
    /// 例：10 GiB 显示「10 GB」，不再出现 ByteCountFormatter 的十进制 2.15 GB。
    static func bytes(_ value: Int64) -> String {
        guard value > 0 else { return "0 B" }
        if value < 1024 { return "\(value) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var size = Double(value) / 1024.0
        var unit = 0
        while size >= 1024 && unit < units.count - 1 {
            size /= 1024
            unit += 1
        }
        var text = String(format: "%.1f", size)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return text + " " + units[unit]
    }

    private static let utcFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFallback: ISO8601DateFormatter = ISO8601DateFormatter()

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    static func date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        if let date = utcFormatter.date(from: raw) { return date }
        if let date = isoFormatter.date(from: raw) { return date }
        return isoFallback.date(from: raw)
    }

    static func time(_ raw: String?) -> String {
        guard let date = date(raw) else { return raw ?? "—" }
        return displayFormatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        fullFormatter.string(from: date)
    }
}

// MARK: - MIME 推断

enum DriveMime {
    static func guess(_ name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "txt", "md", "markdown", "log", "csv": return "text/plain"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic", "heif": return "image/heic"
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "pdf": return "application/pdf"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - 解码辅助

enum DriveDecode {
    static func int64<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int64 {
        if let value = try? c.decode(Int64.self, forKey: key) { return value }
        if let value = try? c.decode(Int.self, forKey: key) { return Int64(value) }
        if let value = try? c.decode(Double.self, forKey: key) { return Int64(value) }
        if let text = try? c.decode(String.self, forKey: key) { return Int64(text) ?? 0 }
        return 0
    }

    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int {
        if let value = try? c.decode(Int.self, forKey: key) { return value }
        if let value = try? c.decode(Double.self, forKey: key) { return Int(value) }
        if let text = try? c.decode(String.self, forKey: key) { return Int(text) ?? 0 }
        return 0
    }
}
