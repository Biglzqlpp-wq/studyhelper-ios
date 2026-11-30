import AVFoundation
import Combine
import Foundation
import MediaPlayer

// MARK: - 3 随身离线音频库
//
// 把四类音频收进同一个播放器：
// - 英语听力：随包 / 服务端精听句子；
// - 单词拼读：高考词表单词；
// - 文言文朗读：必背古诗文逐句；
// - 我的复述：口语日记、古诗文跟读、三分钟小老师录音。
// 前三类复用 VoiceAudioService（服务端 TTS → 缓存 → 离线语音包 → 系统语音），
// 第四类直接播放本机文件。支持后台播放、单句循环与睡眠定时。

enum OfflineAudioCategory: String, CaseIterable, Identifiable {
    case listening = "英语听力"
    case word = "单词拼读"
    case verse = "文言文朗读"
    case record = "我的复述"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .listening: return "headphones"
        case .word: return "textformat.abc"
        case .verse: return "text.book.closed"
        case .record: return "mic"
        }
    }

    var language: String {
        switch self {
        case .listening, .word: return "en-US"
        default: return "zh-CN"
        }
    }

    var style: VoiceStyle {
        switch self {
        case .listening: return .sentence
        case .word: return .word
        case .verse, .record: return .passage
        }
    }
}

struct OfflineAudioTrack: Identifiable, Hashable {
    let id: String
    let category: OfflineAudioCategory
    let title: String
    let subtitle: String
    let text: String
    let language: String
    let styleRaw: String
    let fileURL: URL?
    let recordedAt: Date?

    var style: VoiceStyle { VoiceStyle(rawValue: styleRaw) ?? .sentence }
}

@MainActor
final class OfflineAudioLibrary: ObservableObject {
    static let shared = OfflineAudioLibrary()

    @Published private(set) var tracks: [OfflineAudioTrack] = []
    @Published private(set) var cachedIDs: Set<String> = []
    @Published private(set) var syncing = false
    @Published private(set) var syncMessage: String?
    @Published private(set) var lastError: String?

    private let fm = FileManager.default
    private init() {}

    func prepare(sync: SyncEngine) async {
        if let endpoint = await sync.examEndpoint() {
            VoiceAudioService.shared.configure(baseURL: endpoint.baseURL,
                                               user: endpoint.user,
                                               token: endpoint.token)
        }
        reload()
    }

    func reload() {
        tracks = Self.buildTracks()
        refreshCache()
        syncMessage = nil
        lastError = nil
    }

    func counts(_ category: OfflineAudioCategory) -> (total: Int, cached: Int) {
        let list = tracks.filter { $0.category == category }
        let cached = list.filter { cachedIDs.contains($0.id) }.count
        return (list.count, cached)
    }

    func isCached(_ track: OfflineAudioTrack) -> Bool {
        cachedIDs.contains(track.id)
    }

    /// 把服务端音频落到本地缓存；已在本机 / 离线包里的条目直接返回 true。
    @discardableResult
    func cache(_ track: OfflineAudioTrack) async -> Bool {
        if let fileURL = track.fileURL {
            let exists = fm.fileExists(atPath: fileURL.path)
            if exists { cachedIDs.insert(track.id) }
            return exists
        }
        if VoiceAudioService.shared.localClip(text: track.text,
                                              language: track.language,
                                              style: track.style) != nil {
            cachedIDs.insert(track.id)
            return true
        }
        if VoicePackStore.shared.clip(text: track.text,
                                      language: track.language,
                                      style: track.style) != nil {
            cachedIDs.insert(track.id)
            return true
        }
        let url = await VoiceAudioService.shared.resolve(text: track.text,
                                                         language: track.language,
                                                         style: track.style)
        guard url != nil else { return false }
        cachedIDs.insert(track.id)
        return true
    }

    /// 按类缓存，单次最多 40 条，避免一次把整包拉满。
    func cacheCategory(_ category: OfflineAudioCategory, limit: Int = 40) async {
        guard !syncing else { return }
        let targets = tracks
            .filter { $0.category == category && !cachedIDs.contains($0.id) }
            .prefix(limit)
        guard !targets.isEmpty else {
            syncMessage = "\(category.rawValue)已经全部在本地。"
            return
        }
        syncing = true
        defer { syncing = false }
        lastError = nil
        var done = 0
        var index = 0
        for track in targets {
            if Task.isCancelled { break }
            index += 1
            syncMessage = "正在缓存 \(index)/\(targets.count)…"
            if await cache(track) { done += 1 }
        }
        syncMessage = done == targets.count
            ? "已缓存 \(done) 条到本地。"
            : "已缓存 \(done) 条；未联网的条目下次可继续补。"
        if done == 0 {
            lastError = "服务端音频不可用，已保留离线包与系统语音兜底。"
        }
    }

    private func refreshCache() {
        var ids = Set<String>()
        for track in tracks {
            if let fileURL = track.fileURL {
                if fm.fileExists(atPath: fileURL.path) { ids.insert(track.id) }
                continue
            }
            if VoiceAudioService.shared.localClip(text: track.text,
                                                  language: track.language,
                                                  style: track.style) != nil {
                ids.insert(track.id)
                continue
            }
            if VoicePackStore.shared.clip(text: track.text,
                                          language: track.language,
                                          style: track.style) != nil {
                ids.insert(track.id)
            }
        }
        cachedIDs = ids
    }

    // MARK: - 构建音轨

    private static func buildTracks() -> [OfflineAudioTrack] {
        var tracks: [OfflineAudioTrack] = []
        tracks.append(contentsOf: listeningTracks())
        tracks.append(contentsOf: wordTracks())
        tracks.append(contentsOf: verseTracks())
        tracks.append(contentsOf: recordingTracks())
        return tracks
    }

    private static func listeningTracks() -> [OfflineAudioTrack] {
        guard let bank = ListeningBank.bundled else { return [] }
        var tracks: [OfflineAudioTrack] = []
        for material in bank.items {
            let sentences = ListeningSentence.split(material.text)
            for (index, sentence) in sentences.prefix(3).enumerated() {
                let unit = material.unit.isEmpty ? "精听" : material.unit
                tracks.append(OfflineAudioTrack(
                    id: "listen:\(material.id):\(index)",
                    category: .listening,
                    title: "第 \(index + 1) 句 · \(unit)",
                    subtitle: truncate(material.zh.isEmpty ? material.text : material.zh, 42),
                    text: sentence.text,
                    language: "en-US",
                    styleRaw: VoiceStyle.sentence.rawValue,
                    fileURL: nil,
                    recordedAt: nil
                ))
            }
        }
        return tracks
    }

    private static func wordTracks() -> [OfflineAudioTrack] {
        VocabLibrary.curated.map { word in
            OfflineAudioTrack(
                id: "word:\(word.id)",
                category: .word,
                title: word.word,
                subtitle: [word.phonetic, word.cn].filter { !$0.isEmpty }.joined(separator: " · "),
                text: word.word,
                language: "en-US",
                styleRaw: VoiceStyle.word.rawValue,
                fileURL: nil,
                recordedAt: nil
            )
        }
    }

    private static func verseTracks() -> [OfflineAudioTrack] {
        var tracks: [OfflineAudioTrack] = []
        for passage in ReciteLibrary.passages {
            for (index, line) in VerseSplitter.lines(for: passage).prefix(12).enumerated() {
                tracks.append(OfflineAudioTrack(
                    id: "verse:\(line.id)",
                    category: .verse,
                    title: "\(passage.title) · 第 \(index + 1) 句",
                    subtitle: truncate(line.text, 42),
                    text: line.text,
                    language: "zh-CN",
                    styleRaw: VoiceStyle.passage.rawValue,
                    fileURL: nil,
                    recordedAt: nil
                ))
            }
        }
        return tracks
    }

    private static func recordingTracks() -> [OfflineAudioTrack] {
        let folders: [(String, String)] = [
            ("mini-teacher", "知识点复述"),
            ("verse", "古诗文跟读"),
            ("spoken-diary", "口语日记")
        ]
        let fm = FileManager.default
        var tracks: [OfflineAudioTrack] = []
        for (folder, label) in folders {
            let dir = LFAudioCapture.documentsDirectory.appendingPathComponent(folder, isDirectory: true)
            guard let files = try? fm.contentsOfDirectory(at: dir,
                                                          includingPropertiesForKeys: [.contentModificationDateKey],
                                                          options: [.skipsHiddenFiles]) else { continue }
            for file in files {
                let ext = file.pathExtension.lowercased()
                guard ["m4a", "mp3", "wav", "caf"].contains(ext) else { continue }
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                tracks.append(OfflineAudioTrack(
                    id: "record:\(folder):\(file.lastPathComponent)",
                    category: .record,
                    title: label,
                    subtitle: file.deletingPathExtension().lastPathComponent,
                    text: "",
                    language: "zh-CN",
                    styleRaw: VoiceStyle.sentence.rawValue,
                    fileURL: file,
                    recordedAt: values?.contentModificationDate
                ))
            }
        }
        return tracks.sorted { ($0.recordedAt ?? .distantPast) > ($1.recordedAt ?? .distantPast) }
    }

    private static func truncate(_ text: String, _ limit: Int) -> String {
        let clean = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > limit else { return clean }
        return String(clean.prefix(limit)) + "…"
    }
}

// MARK: - 播放器

@MainActor
final class OfflineAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = OfflineAudioPlayer()

    @Published private(set) var track: OfflineAudioTrack?
    @Published private(set) var playing = false
    @Published private(set) var paused = false
    @Published private(set) var loop = false
    @Published private(set) var sleepRemaining: Int?
    @Published private(set) var failure: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var queue: [OfflineAudioTrack] = []
    private var index = 0
    private var loadTask: Task<Void, Never>?
    private var generation = 0
    private var sleepTimer: Timer?
    private var remoteConfigured = false

    override init() {
        super.init()
        synthesizer.delegate = self
        configureRemoteCommands()
    }

    var sleepText: String? {
        guard let remaining = sleepRemaining else { return nil }
        return String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var loopText: String { loop ? "单句循环开" : "单句循环关" }

    func play(queue: [OfflineAudioTrack], startAt start: Int) {
        guard !queue.isEmpty else { return }
        self.queue = queue
        index = max(0, min(start, queue.count - 1))
        startCurrent()
    }

    func toggle(queue: [OfflineAudioTrack], track selected: OfflineAudioTrack) {
        if playing, track?.id == selected.id {
            pause()
            return
        }
        if paused, track?.id == selected.id {
            resume()
            return
        }
        let position = queue.firstIndex { $0.id == selected.id } ?? 0
        play(queue: queue, startAt: position)
    }

    func pause() {
        guard playing, !paused else { return }
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.pause()
        synthesizer.pauseSpeaking(at: .immediate)
        playing = false
        paused = true
    }

    func resume() {
        guard paused else { return }
        configureSession()
        if let audioPlayer {
            audioPlayer.play()
        } else if synthesizer.isPaused {
            synthesizer.continueSpeaking()
        } else {
            paused = false
            startCurrent()
            return
        }
        paused = false
        playing = true
    }

    func stop() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking(at: .immediate)
        queue = []
        index = 0
        track = nil
        playing = false
        paused = false
        cancelSleepTimer()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next() {
        guard !queue.isEmpty else { return }
        index = (index + 1) % queue.count
        startCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        index = (index - 1 + queue.count) % queue.count
        startCurrent()
    }

    func toggleLoop() {
        loop.toggle()
    }

    func setSleep(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepRemaining = minutes * 60
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let remaining = self.sleepRemaining else { return }
                if remaining <= 1 {
                    self.sleepRemaining = nil
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    if self.playing || self.paused {
                        self.pause()
                        self.failure = "睡眠定时已到，播放已暂停。"
                    }
                } else {
                    self.sleepRemaining = remaining - 1
                }
            }
        }
        sleepTimer = timer
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepRemaining = nil
    }

    // MARK: - 播放实现

    private func startCurrent() {
        guard queue.indices.contains(index) else { return }
        generation += 1
        let token = generation
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking(at: .immediate)
        configureSession()

        let current = queue[index]
        track = current
        playing = true
        paused = false
        failure = nil
        refreshNowPlaying()

        if let fileURL = current.fileURL {
            if let audio = try? AVAudioPlayer(contentsOf: fileURL) {
                audio.delegate = self
                audio.prepareToPlay()
                audioPlayer = audio
                if audio.play() { return }
            }
            failure = "这条录音暂时无法播放。"
            playing = false
            return
        }

        loadTask = Task { [weak self] in
            let url = await VoiceAudioService.shared.resolve(text: current.text,
                                                             language: current.language,
                                                             style: current.style)
            guard let self, !Task.isCancelled, token == self.generation else { return }
            if let url, let audio = try? AVAudioPlayer(contentsOf: url) {
                audio.delegate = self
                audio.prepareToPlay()
                self.audioPlayer = audio
                if audio.play() { return }
            }
            self.speakSystem(current, token: token)
        }
    }

    private func speakSystem(_ item: OfflineAudioTrack, token: Int) {
        guard token == generation, !paused else { return }
        configureSession()
        let utterance = AVSpeechUtterance(string: item.text)
        utterance.voice = Self.voice(language: item.language)
        utterance.rate = item.style == .word ? 0.45 : 0.46
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    private func handleFinished() {
        audioPlayer = nil
        guard playing || paused, !paused else {
            playing = false
            return
        }
        if loop {
            startCurrent()
            return
        }
        guard index + 1 < queue.count else {
            playing = false
            paused = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        index += 1
        startCurrent()
    }

    private static func voice(language: String) -> AVSpeechSynthesisVoice? {
        let prefix = language.lowercased()
        let candidates = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix(prefix) }
            .sorted { left, right in
                let l = left.quality == .premium ? 3 : (left.quality == .enhanced ? 2 : 1)
                let r = right.quality == .premium ? 3 : (right.quality == .enhanced ? 2 : 1)
                return l > r
            }
        return candidates.first ?? AVSpeechSynthesisVoice(language: language)
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
    }

    private func refreshNowPlaying() {
        guard let track else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: "学习助手 · \(track.category.rawValue)",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        guard !remoteConfigured else { return }
        remoteConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.playing { self.pause() } else { self.resume() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, player === self.audioPlayer else { return }
            self.handleFinished()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.handleFinished()
        }
    }
}