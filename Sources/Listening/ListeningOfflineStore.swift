import Foundation
import Combine

/// 英语精听的离线包：把当前教材的句子文本、释义、题目与答案写到本机。
/// 声音由系统英语语音在本机合成，所以断网、飞行模式也能逐句播放；
/// 包体本身只保存文本，不下载第三方音频。
@MainActor
final class ListeningOfflineStore: ObservableObject {
    static let shared = ListeningOfflineStore()

    @Published private(set) var sizes: [String: Int] = [:]
    @Published private(set) var dates: [String: String] = [:]
    @Published private(set) var errorText: String?

    private let fileManager = FileManager.default

    private init() { reload() }

    private var baseDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("ListeningPacks", isDirectory: true)
    }

    private func url(book: String) -> URL {
        baseDirectory.appendingPathComponent("\(safe(book)).json")
    }

    private func safe(_ text: String) -> String {
        text.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }

    func reload() {
        guard let names = try? fileManager.contentsOfDirectory(atPath: baseDirectory.path) else {
            sizes = [:]
            dates = [:]
            return
        }
        var newSizes: [String: Int] = [:]
        var newDates: [String: String] = [:]
        for name in names where name.hasSuffix(".json") {
            let fileURL = baseDirectory.appendingPathComponent(name)
            let book = String(name.dropLast(5))
            let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path)
            newSizes[book] = (attributes?[.size] as? NSNumber)?.intValue ?? 0
            if let data = try? Data(contentsOf: fileURL),
               let pack = try? JSONDecoder().decode(ListeningPackFile.self, from: data) {
                newDates[book] = pack.savedAt
            }
        }
        sizes = newSizes
        dates = newDates
    }

    func isPacked(_ book: String) -> Bool { sizes[book] != nil }

    func sizeText(_ book: String) -> String {
        guard let bytes = sizes[book] else { return "未下载" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    func totalBytes() -> Int { sizes.values.reduce(0, +) }

    func download(book: String, materials: [ListeningMaterial]) {
        guard !materials.isEmpty else {
            errorText = "这个教材还没有可打包的句子。"
            return
        }
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let pack = ListeningPackFile(book: book,
                                         savedAt: ListeningProgress.stamp(),
                                         items: materials)
            let data = try JSONEncoder().encode(pack)
            try data.write(to: url(book: book), options: .atomic)
            errorText = nil
            reload()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func delete(_ book: String) {
        try? fileManager.removeItem(at: url(book: book))
        reload()
    }

    /// 读出已下载的素材；页面可以优先展示离线包内容，再用在线进度覆盖。
    func materials(book: String) -> [ListeningMaterial] {
        guard let data = try? Data(contentsOf: url(book: book)),
              let pack = try? JSONDecoder().decode(ListeningPackFile.self, from: data) else {
            return []
        }
        return pack.items
    }
}

struct ListeningPackFile: Codable {
    var book: String
    var savedAt: String
    var items: [ListeningMaterial]
}