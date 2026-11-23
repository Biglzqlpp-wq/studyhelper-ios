import Foundation
import CryptoKit

/// 内容缓存（纯数据）。
///
/// - 目录：`Application Support/StudyHelperContent/`
/// - 索引：`index.json`（manifest 版本 + 每个数据集元信息）
/// - 数据集：`ds-<SHA256(id) 前 16 位>.json`，全 ASCII 文件名
/// - 线程安全：读词库可能来自非主线程，统一用递归锁；写入采用原子替换。
final class ContentCache {
    static let shared = ContentCache()

    struct Meta: Codable, Equatable {
        var id: String
        var kind: String
        var version: String
        var schemaVersion: Int
        var count: Int
        var file: String
    }

    struct Index: Codable {
        var schemaVersion: Int
        var manifestVersion: String
        var manifestEtag: String
        var datasets: [Meta]
    }

    private let lock = NSRecursiveLock()
    private let root: URL
    private var index: Index
    private var vocabMemo: [VocabWord]?
    private var quoteMemo: [DailyQuote]?

    private init() {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory,
                               in: .userDomainMask,
                               appropriateFor: nil,
                               create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        root = base.appendingPathComponent("StudyHelperContent", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        let indexURL = root.appendingPathComponent("index.json")
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode(Index.self, from: data) {
            index = decoded
        } else {
            index = Index(schemaVersion: 1, manifestVersion: "", manifestEtag: "", datasets: [])
        }
    }

    // MARK: - 查询

    func manifestState() -> (version: String, etag: String) {
        lock.lock(); defer { lock.unlock() }
        return (index.manifestVersion, index.manifestEtag)
    }

    func meta(for id: String) -> Meta? {
        lock.lock(); defer { lock.unlock() }
        return index.datasets.first { $0.id == id }
    }

    func allMeta() -> [Meta] {
        lock.lock(); defer { lock.unlock() }
        return index.datasets
    }

    func data(for id: String) -> Data? {
        lock.lock()
        let file = index.datasets.first { $0.id == id }?.file
        lock.unlock()
        guard let file else { return nil }
        return try? Data(contentsOf: root.appendingPathComponent(file))
    }

    // MARK: - 写入

    func saveManifest(version: String, etag: String) {
        lock.lock(); defer { lock.unlock() }
        index.manifestVersion = version
        index.manifestEtag = etag
        persist()
    }

    @discardableResult
    func write(data: Data, meta: Meta) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let file = Self.fileName(for: meta.id)
        let url = root.appendingPathComponent(file)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return false
        }
        var copy = meta
        copy.file = file
        index.datasets.removeAll { $0.id == meta.id }
        index.datasets.append(copy)
        vocabMemo = nil
        quoteMemo = nil
        persist()
        return true
    }

    /// 缓存损坏时丢弃单个数据集，下次同步会重新拉取。
    func remove(id: String) {
        lock.lock(); defer { lock.unlock() }
        guard let hit = index.datasets.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(hit.file))
        index.datasets.removeAll { $0.id == id }
        vocabMemo = nil
        quoteMemo = nil
        persist()
    }

    // MARK: - 词库叠加

    /// 缓存里的全部词条；任何解析失败都只跳过，不影响内置词库。
    func cachedVocabWords() -> [VocabWord] {
        lock.lock(); defer { lock.unlock() }
        if let vocabMemo { return vocabMemo }

        var seen = Set<String>()
        var words: [VocabWord] = []
        for meta in index.datasets where meta.kind == "vocab" {
            guard let data = try? Data(contentsOf: root.appendingPathComponent(meta.file)),
                  let payload = try? JSONDecoder().decode(VocabDataset.self, from: data) else { continue }
            for item in payload.items {
                let word = item.word.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !word.isEmpty else { continue }
                let id = word.lowercased()
                guard !seen.contains(id) else { continue }
                seen.insert(id)
                words.append(VocabWord(word: word,
                                       phonetic: item.phonetic ?? "",
                                       pos: item.pos ?? "",
                                       cn: item.cn ?? "",
                                       examples: item.examples ?? []))
            }
        }
        vocabMemo = words
        return words
    }

    // MARK: - 名句叠加

    /// 缓存里的全部名句；任何解析失败都只跳过，不影响内置名句。
    func cachedQuotes() -> [DailyQuote] {
        lock.lock(); defer { lock.unlock() }
        if let quoteMemo { return quoteMemo }

        var seen = Set<String>()
        var quotes: [DailyQuote] = []
        for meta in index.datasets where meta.kind == "quote" {
            guard let data = try? Data(contentsOf: root.appendingPathComponent(meta.file)),
                  let payload = try? JSONDecoder().decode(QuoteDataset.self, from: data) else { continue }
            for item in payload.items {
                let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let rawID = (item.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let id = rawID.isEmpty ? "t:" + String(text.prefix(24)) : rawID
                guard !seen.contains(id) else { continue }
                seen.insert(id)
                quotes.append(DailyQuote(id: id,
                                         text: text,
                                         source: (item.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                         author: (item.author ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                         detail: (item.detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                         fromServer: true))
            }
        }
        quoteMemo = quotes
        return quotes
    }

    // MARK: - 私有

    private func persist() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: root.appendingPathComponent("index.json"), options: .atomic)
    }

    private static func fileName(for id: String) -> String {
        let digest = SHA256.hash(data: Data(id.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "ds-" + String(hex.prefix(16)) + ".json"
    }
}
