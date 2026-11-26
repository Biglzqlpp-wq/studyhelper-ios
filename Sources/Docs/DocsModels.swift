import Foundation

// MARK: - 学习文档模型
// 对应服务端 /api/docs/*，与网页端共用同一份列表与文件。
// 字段一律容错：缺字段 / 数字类型漂移都不让整页解析失败。

struct DocsItem: Identifiable, Equatable {
    let id: String
    let title: String
    let subject: String
    let summary: String
    let tags: [String]
    let createdAt: String
    let formats: [String]
    let sizes: [String: Int64]
    let totalBytes: Int64

    var hasPDF: Bool { formats.contains("pdf") }
    var hasDocx: Bool { formats.contains("docx") }

    /// 优先 PDF；没有 PDF 时退回 DOCX，保证 iOS 端两套都能打开。
    var preferredFormat: String {
        if hasPDF { return "pdf" }
        if hasDocx { return "docx" }
        return formats.first ?? "pdf"
    }

    var dateText: String { DocsFormat.time(createdAt) }
    var sizeText: String { DocsFormat.bytes(totalBytes) }
}

extension DocsItem: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, title, subject, summary, tags, createdAt, formats, sizes, totalBytes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "未命名文档"
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        formats = (try? c.decodeIfPresent([String].self, forKey: .formats)) ?? []
        sizes = (try? c.decodeIfPresent([String: Int64].self, forKey: .sizes)) ?? [:]
        if let value = try? c.decodeIfPresent(Int64.self, forKey: .totalBytes) {
            totalBytes = value
        } else if let value = try? c.decodeIfPresent(Double.self, forKey: .totalBytes) {
            totalBytes = Int64(value)
        } else {
            totalBytes = sizes.values.reduce(0, +)
        }
    }
}

struct DocsListEnvelope: Decodable {
    let ok: Bool
    let docs: [DocsItem]
    let count: Int
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, docs, count, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        docs = (try? c.decodeIfPresent([DocsItem].self, forKey: .docs)) ?? []
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? docs.count
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DocsCreateEnvelope: Decodable {
    let ok: Bool
    let jobId: String?
    let code: String?
    let error: String?

    private enum CodingKeys: String, CodingKey { case ok, jobId, code, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        jobId = try? c.decodeIfPresent(String.self, forKey: .jobId)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DocsJob: Decodable, Equatable {
    let id: String
    let status: String
    let progress: String
    let percent: Int
    let docId: String
    let error: String

    private enum CodingKeys: String, CodingKey { case id, status, progress, percent, docId, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        progress = (try? c.decodeIfPresent(String.self, forKey: .progress)) ?? ""
        if let value = try? c.decodeIfPresent(Int.self, forKey: .percent) {
            percent = value
        } else if let value = try? c.decodeIfPresent(Double.self, forKey: .percent) {
            percent = Int(value)
        } else {
            percent = 0
        }
        docId = (try? c.decodeIfPresent(String.self, forKey: .docId)) ?? ""
        error = (try? c.decodeIfPresent(String.self, forKey: .error)) ?? ""
    }
}

// MARK: - 展示格式

enum DocsFormat {
    static func bytes(_ value: Int64) -> String {
        guard value > 0 else { return "0 B" }
        if value < 1024 { return "\(value) B" }
        let units = ["KB", "MB", "GB"]
        var size = Double(value) / 1024
        var unit = 0
        while size >= 1024 && unit < units.count - 1 {
            size /= 1024
            unit += 1
        }
        var text = String(format: "%.1f", size)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return text + " " + units[unit]
    }

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoPlain = ISO8601DateFormatter()

    private static let display: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    static func time(_ raw: String) -> String {
        guard !raw.isEmpty else { return "—" }
        if let date = iso.date(from: raw) ?? isoPlain.date(from: raw) {
            return display.string(from: date)
        }
        return raw
    }
}