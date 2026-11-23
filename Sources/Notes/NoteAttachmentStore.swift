import Foundation
import UIKit

/// 笔记原件附件（存本机 Documents，不进同步 JSON 的字节）。
struct NoteAttachmentFile: Identifiable, Hashable {
    let file: String
    let name: String
    let bytes: Int
    let type: String

    var id: String { file }
}

enum NoteAttachmentError: LocalizedError {
    case emptyImage
    case tooLarge(String)
    case totalTooLarge

    var errorDescription: String? {
        switch self {
        case .emptyImage:
            return "图片数据为空，请重新选择"
        case .tooLarge(let name):
            return "\(name) 超过 20MB，请换一张或压缩后再存"
        case .totalTooLarge:
            return "原件合计超过 50MB，请减少张数后再存"
        }
    }
}

/// 原版笔记的附件落盘。每条笔记一个 id，文件名 `noteId-序号.扩展名`，
/// JSON 里只存相对文件名与元信息，避免把大图塞进同步存档。
enum NoteAttachmentStore {
    static let maxFileBytes = 20 * 1024 * 1024
    static let maxTotalBytes = 50 * 1024 * 1024

    static func directory(space: String) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("StudyHelper/attachments/\(space)", isDirectory: true)
    }

    static func url(for file: String, space: String) -> URL {
        directory(space: space).appendingPathComponent(file)
    }

    /// 写入一张原图，返回可直接放进 `ios.notes[].attachments` 的字典。
    static func save(data: Data,
                     noteId: String,
                     index: Int,
                     name: String,
                     space: String) throws -> [String: Any] {
        guard !data.isEmpty else { throw NoteAttachmentError.emptyImage }
        if data.count > maxFileBytes { throw NoteAttachmentError.tooLarge(name) }
        let ext = fileExtension(name: name, data: data)
        let file = "\(noteId)-\(index + 1).\(ext)"
        let dir = directory(space: space)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent(file), options: .atomic)
        return [
            "file": file,
            "name": name,
            "bytes": data.count,
            "type": mimeType(ext)
        ]
    }

    static func image(_ attachment: NoteAttachmentFile, space: String) -> UIImage? {
        UIImage(contentsOfFile: url(for: attachment.file, space: space).path)
    }

    static func delete(_ attachments: [NoteAttachmentFile], space: String) {
        for attachment in attachments {
            try? FileManager.default.removeItem(at: url(for: attachment.file, space: space))
        }
    }

    static func fileExtension(name: String, data: Data) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if !ext.isEmpty { return ext }
        if let sniffed = ExamUploadImage.sniff(data) { return sniffed }
        return "jpg"
    }

    private static func mimeType(_ ext: String) -> String {
        switch ext {
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "gif": return "image/gif"
        default: return "image/jpeg"
        }
    }
}
