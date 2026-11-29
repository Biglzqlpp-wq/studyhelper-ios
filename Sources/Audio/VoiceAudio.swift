import Foundation
import CryptoKit

/// 三层语音：服务端神经语音（本地缓存）→ 随包/热更新离线语音包 → 系统语音。
///
/// - 在线时以服务端 `/api/tts/config` 的音色、语速为准，缓存键包含这些参数，
///   服务端一改参数客户端就会自然合成并切到新音频。
/// - 离线包与在线音频使用完全相同的 key 规则；无网或服务端失败时直接读包内 mp3。
/// - 离线包可以整包热更新：客户端对比 `/api/tts/pack/manifest` 的版本后按需下载，
///   不用重新安装 App。

enum VoiceStyle: String, Codable {
    case word
    case sentence
    case passage
}

struct VoiceProsody: Codable, Equatable {
    var voice: String
    var rate: String
    var pitch: String
}

/// 服务端音色/语速配置。默认值与服务端 `data/tts-config.json`、
/// `tts-service.py` 的标定保持一致：英文 -10%（约 143 词/分），中文 +0%（约 4 字/秒）。
struct VoiceConfig: Codable, Equatable {
    struct Lang: Codable, Equatable {
        var word: VoiceProsody
        var sentence: VoiceProsody
        var passage: VoiceProsody

        subscript(style: VoiceStyle) -> VoiceProsody {
            switch style {
            case .word: return word
            case .sentence: return sentence
            case .passage: return passage
            }
        }

        static let en = Lang(word: VoiceProsody(voice: "en-US-EmmaMultilingualNeural", rate: "-10%", pitch: "+0Hz"),
                             sentence: VoiceProsody(voice: "en-US-EmmaMultilingualNeural", rate: "-10%", pitch: "+0Hz"),
                             passage: VoiceProsody(voice: "en-US-EmmaMultilingualNeural", rate: "-10%", pitch: "+0Hz"))
        static let zh = Lang(word: VoiceProsody(voice: "zh-CN-XiaoxiaoNeural", rate: "+0%", pitch: "+0Hz"),
                             sentence: VoiceProsody(voice: "zh-CN-XiaoxiaoNeural", rate: "+0%", pitch: "+0Hz"),
                             passage: VoiceProsody(voice: "zh-CN-YunyangNeural", rate: "+0%", pitch: "+0Hz"))

        enum CodingKeys: String, CodingKey { case word, sentence, passage }

        init(word: VoiceProsody, sentence: VoiceProsody, passage: VoiceProsody) {
            self.word = word
            self.sentence = sentence
            self.passage = passage
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func spec(_ key: CodingKeys) -> VoiceProsody? {
                guard let value = try? c.decodeIfPresent(VoiceProsody.self, forKey: key) else { return nil }
                return value
            }
            let fallback = Lang.en
            word = spec(.word) ?? fallback.word
            sentence = spec(.sentence) ?? fallback.sentence
            passage = spec(.passage) ?? fallback.passage
        }
    }

    var version: String
    var en: Lang
    var zh: Lang

    static let fallback = VoiceConfig(version: "2026-11-29.1", en: .en, zh: .zh)

    func spec(language: String, style: VoiceStyle) -> VoiceProsody {
        language.lowercased().hasPrefix("zh") ? zh[style] : en[style]
    }
}

enum VoiceAudioCatalog {
    static func langKey(_ language: String) -> String {
        language.lowercased().hasPrefix("zh") ? "zh" : "en"
    }

    static func hash(_ raw: String) -> String {
        SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 与服务端 tts-service.py 完全一致：tts.v1|lang|voice|rate|pitch|text。
    static func clipKey(text: String, language: String, spec: VoiceProsody) -> String {
        hash("tts.v1|\(language)|\(spec.voice)|\(spec.rate)|\(spec.pitch)|\(text)")
    }

    /// 只按「语言 + 文体 + 正文」找离线包里的同一条音频。
    /// 服务端改了音色、而离线包还没更新时，用它保证仍然能出声。
    static func looseKey(text: String, language: String, style: VoiceStyle) -> String {
        hash("tts.text.v1|\(langKey(language))|\(style.rawValue)|\(text)")
    }

    /// 与服务端音频请求保持同样的切分：古诗文按段，超长段再按句切。
    static func segments(_ text: String, style: VoiceStyle) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if style != .passage { return splitIfLong(trimmed) }

        var result: [String] = []
        for line in trimmed.components(separatedBy: "\n") {
            let part = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            result.append(contentsOf: splitIfLong(part))
        }
        return result.isEmpty ? [trimmed] : result
    }

    private static func splitIfLong(_ text: String) -> [String] {
        guard text.count > 900 else { return [text] }
        var result: [String] = []
        var buffer = ""
        for character in text {
            buffer.append(character)
            let boundary = "。！？!?".contains(character)
            if (boundary && buffer.count >= 160) || buffer.count >= 900 {
                let piece = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { result.append(piece) }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(tail) }
        return result.isEmpty ? [text] : result
    }
}

// MARK: - 离线语音包

struct VoicePackItem: Codable {
    let k: String
    let t: String
    let lang: String
    let style: String
    let f: String
    let b: Int?
}

struct VoicePackManifest: Codable {
    let schemaVersion: Int?
    let version: String
    let generatedAt: String?
    let configVersion: String?
    let count: Int?
    let bytes: Int?
    let items: [VoicePackItem]
}

@MainActor
final class VoicePackStore {
    static let shared = VoicePackStore()

    private let fm = FileManager.default
    private let installedRoot: URL
    private let installedFiles: URL
    private let bundleRoot: URL?

    private(set) var installedManifest: VoicePackManifest?
    private(set) var bundleManifest: VoicePackManifest?
    private(set) var currentVersion: String = ""

    private var exact: [String: URL] = [:]
    private var loose: [String: URL] = [:]

    private init() {
        let base = (try? fm.url(for: .applicationSupportDirectory,
                               in: .userDomainMask,
                               appropriateFor: nil,
                               create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        installedRoot = base
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("VoicePack", isDirectory: true)
        installedFiles = installedRoot.appendingPathComponent("files", isDirectory: true)
        bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("Audio", isDirectory: true)
        reload()
    }

    func reload() {
        installedManifest = loadManifest(from: installedRoot)
        bundleManifest = loadManifest(from: bundleRoot)
        currentVersion = installedManifest?.version ?? bundleManifest?.version ?? ""

        exact = [:]
        loose = [:]
        if let bundleRoot, let manifest = bundleManifest {
            index(manifest, filesRoot: bundleRoot)
        }
        if let manifest = installedManifest {
            index(manifest, filesRoot: installedFiles)
        }
    }

    func clip(forKey key: String) -> URL? {
        guard let url = exact[key], fm.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func clip(text: String, language: String, style: VoiceStyle) -> URL? {
        let specKey = VoiceAudioCatalog.looseKey(text: text, language: language, style: style)
        guard let url = loose[specKey], fm.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// 已安装包和随包都没有可用文件时才需要下载，避免同版本时重复拉取整包。
    func needsDownload(_ item: VoicePackItem) -> Bool {
        guard let expected = item.b else { return false }
        if fileMatches(installedFileURL(item), expected: expected) { return false }
        if let bundleRoot, fileMatches(bundleRoot.appendingPathComponent(item.f), expected: expected) { return false }
        return true
    }

    private func fileMatches(_ url: URL, expected: Int) -> Bool {
        guard fm.fileExists(atPath: url.path) else { return false }
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.intValue == expected
    }

    /// 离线包下载落盘位置（热更新用）。
    var installRoot: URL { installedRoot }
    var installFilesRoot: URL { installedFiles }

    func installManifest(_ manifest: VoicePackManifest) throws {
        try fm.createDirectory(at: installedRoot, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: installedRoot.appendingPathComponent("manifest.json"), options: .atomic)
        reload()
    }

    func installedFileURL(_ item: VoicePackItem) -> URL {
        installedFiles.appendingPathComponent(item.f)
    }

    private func loadManifest(from root: URL?) -> VoicePackManifest? {
        guard let root else { return nil }
        let url = root.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(VoicePackManifest.self, from: data)
    }

    private func index(_ manifest: VoicePackManifest, filesRoot: URL) {
        for item in manifest.items {
            guard !item.f.contains("..") else { continue }
            let url = filesRoot.appendingPathComponent(item.f)
            if let expected = item.b, !fileMatches(url, expected: expected) { continue }
            guard fm.fileExists(atPath: url.path) else { continue }
            exact[item.k] = url
            let style = VoiceStyle(rawValue: item.style) ?? .sentence
            loose[VoiceAudioCatalog.looseKey(text: item.t, language: item.lang, style: style)] = url
        }
    }
}

// MARK: - 三层解析与下载

@MainActor
final class VoiceAudioService {
    static let shared = VoiceAudioService()

    private struct Endpoint {
        let base: URL
        let user: String
        let token: String
    }

    private var endpoint: Endpoint?
    private var config: VoiceConfig
    private var refreshingConfig = false
    private var configAttemptAt = Date.distantPast
    private var serverCooldownUntil: Date?
    private var packSyncing = false
    private var packAttemptAt = Date.distantPast
    private var inflight: Set<String> = []

    private let fm = FileManager.default
    private let configKey = "fx.voice.config"

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    private init() {
        if let data = UserDefaults.standard.data(forKey: configKey),
           let saved = try? JSONDecoder().decode(VoiceConfig.self, from: data) {
            config = saved
        } else {
            config = .fallback
        }
        pruneCacheIfNeeded()
    }

    // MARK: - 配置

    func configure(baseURL: URL, user: String, token: String) {
        let next = Endpoint(base: baseURL, user: user, token: token)
        let changed = endpoint?.base != next.base || endpoint?.user != next.user || endpoint?.token != next.token
        endpoint = next
        if changed {
            configAttemptAt = .distantPast
            serverCooldownUntil = nil
        }
        Task { [weak self] in
            await self?.refreshConfigIfNeeded()
            await self?.syncPackIfNeeded()
        }
    }

    func prosody(language: String, style: VoiceStyle) -> VoiceProsody {
        config.spec(language: language, style: style)
    }

    /// 已下载的服务端音频缓存；不读随包离线包，确保在线时服务端音色优先。
    func localClip(text: String, language: String, style: VoiceStyle) -> URL? {
        let spec = prosody(language: language, style: style)
        let key = VoiceAudioCatalog.clipKey(text: text, language: language, spec: spec)
        return cacheFile(key).flatMap { fileExists($0) ? $0 : nil }
    }

    /// 完整三层：服务端缓存 → 服务端 /api/tts → 离线包精确命中 → 离线包同文兜底 → nil（调用方退回系统语音）。
    func resolve(text: String, language: String, style: VoiceStyle) async -> URL? {
        if let hit = localClip(text: text, language: language, style: style) {
            return hit
        }
        let spec = prosody(language: language, style: style)
        let key = VoiceAudioCatalog.clipKey(text: text, language: language, spec: spec)
        if let downloaded = await fetchClip(text: text, language: language, spec: spec, key: key) {
            return downloaded
        }
        if let packed = VoicePackStore.shared.clip(forKey: key) {
            return packed
        }
        return VoicePackStore.shared.clip(text: text, language: language, style: style)
    }

    /// 预取下一句，在线时减少句间等待；失败不影响当前播放。
    func prefetch(text: String, language: String, style: VoiceStyle) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if localClip(text: trimmed, language: language, style: style) != nil { return }
        guard endpoint != nil, canTryServer else { return }
        let spec = prosody(language: language, style: style)
        let key = VoiceAudioCatalog.clipKey(text: trimmed, language: language, spec: spec)
        guard !inflight.contains(key) else { return }
        Task { [weak self] in
            _ = await self?.fetchClip(text: trimmed, language: language, spec: spec, key: key)
        }
    }

    // MARK: - 服务端音频

    private var canTryServer: Bool {
        guard endpoint != nil else { return false }
        if let until = serverCooldownUntil, Date() < until { return false }
        return true
    }

    private func fetchClip(text: String, language: String, spec: VoiceProsody, key: String) async -> URL? {
        guard let endpoint, canTryServer else { return nil }
        guard !inflight.contains(key) else { return nil }
        inflight.insert(key)
        defer { inflight.remove(key) }

        var request = URLRequest(url: endpoint.base.appendingPathComponent("api/tts"))
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(endpoint.user, forHTTPHeaderField: "X-Study-User")
        request.setValue(endpoint.token, forHTTPHeaderField: "X-Fxly-Token")
        let payload: [String: String] = [
            "text": text,
            "lang": language,
            "voice": spec.voice,
            "rate": spec.rate,
            "pitch": spec.pitch,
            "key": key
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                markServerFailure()
                return nil
            }
            guard let file = cacheFile(key) else { return nil }
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try data.write(to: file, options: .atomic)
            } catch {
                return nil
            }
            serverCooldownUntil = nil
            return file
        } catch {
            if !Task.isCancelled { markServerFailure() }
            return nil
        }
    }

    private func markServerFailure() {
        // 失败后 20 秒内不再尝试服务端，避免离线时每句都等一次超时。
        serverCooldownUntil = Date().addingTimeInterval(20)
    }

    private func cacheFile(_ key: String) -> URL? {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return root?.appendingPathComponent("tts", isDirectory: true)
            .appendingPathComponent(key + ".mp3")
    }

    private func fileExists(_ url: URL) -> Bool {
        guard fm.fileExists(atPath: url.path) else { return false }
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        return size > 0
    }

    // MARK: - 配置与离线包热更新

    private func refreshConfigIfNeeded() async {
        guard !refreshingConfig, let endpoint else { return }
        // 每 5 分钟最多拉一次：服务端改音色/语速后，最迟下次检查就会切到新音频。
        guard Date().timeIntervalSince(configAttemptAt) > 300 else { return }
        refreshingConfig = true
        configAttemptAt = Date()
        defer { refreshingConfig = false }

        var components = URLComponents(url: endpoint.base.appendingPathComponent("api/tts/config"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "user", value: endpoint.user)]
        guard let url = components?.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue(endpoint.user, forHTTPHeaderField: "X-Study-User")
        request.setValue(endpoint.token, forHTTPHeaderField: "X-Fxly-Token")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let fresh = try JSONDecoder().decode(VoiceConfig.self, from: data)
            guard !fresh.version.isEmpty else { return }
            guard fresh != config else { return }
            config = fresh
            if let encoded = try? JSONEncoder().encode(fresh) {
                UserDefaults.standard.set(encoded, forKey: configKey)
            }
        } catch {
            // 用上一次配置或内置默认值；不做任何提示，播放会自动走离线/系统语音。
        }
    }

    private func syncPackIfNeeded() async {
        guard !packSyncing, let endpoint else { return }
        guard Date().timeIntervalSince(packAttemptAt) > 60 else { return }
        packSyncing = true
        packAttemptAt = Date()
        defer { packSyncing = false }

        var components = URLComponents(url: endpoint.base.appendingPathComponent("api/tts/pack/manifest"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "user", value: endpoint.user)]
        guard let url = components?.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue(endpoint.user, forHTTPHeaderField: "X-Study-User")
        request.setValue(endpoint.token, forHTTPHeaderField: "X-Fxly-Token")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let manifest = try? JSONDecoder().decode(VoicePackManifest.self, from: data) else {
            return
        }
        let store = VoicePackStore.shared
        let missingOrStale = manifest.items.contains { store.needsDownload($0) }
        guard (manifest.version != store.currentVersion || missingOrStale), !manifest.items.isEmpty else { return }

        let root = store.installFilesRoot
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        for item in manifest.items {
            let dest = store.installedFileURL(item)
            if let expected = item.b {
                let attrs = try? fm.attributesOfItem(atPath: dest.path)
                if (attrs?[.size] as? NSNumber)?.intValue == expected { continue }
            }
            guard let fileData = await downloadPackFile(item, endpoint: endpoint) else {
                return
            }
            try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileData.write(to: dest, options: .atomic)
        }
        try? store.installManifest(manifest)
    }

    private func downloadPackFile(_ item: VoicePackItem, endpoint: Endpoint) async -> Data? {
        var components = URLComponents(url: endpoint.base.appendingPathComponent("api/tts/pack/file"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "user", value: endpoint.user),
            URLQueryItem(name: "name", value: item.f)
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(endpoint.user, forHTTPHeaderField: "X-Study-User")
        request.setValue(endpoint.token, forHTTPHeaderField: "X-Fxly-Token")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              !data.isEmpty else {
            return nil
        }
        return data
    }

    // MARK: - 缓存清理

    /// 在线音频缓存上限 80MB，超了按最旧删到 60MB。
    private func pruneCacheIfNeeded() {
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let dir = root.appendingPathComponent("tts", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        ) else { return }

        var total = 0
        var rows: [(URL, Date, Int)] = []
        for file in files {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let size = values?.fileSize ?? 0
            total += size
            rows.append((file, values?.contentModificationDate ?? .distantPast, size))
        }
        guard total > 80 * 1024 * 1024 else { return }
        for row in rows.sorted(by: { $0.1 < $1.1 }) {
            try? fm.removeItem(at: row.0)
            total -= row.2
            if total <= 60 * 1024 * 1024 { break }
        }
    }
}