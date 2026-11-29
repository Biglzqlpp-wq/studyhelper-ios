import Foundation
import AVFoundation
import MediaPlayer
import Combine

/// 逐句播放器：一次只取一句，句末回调推进到下一句，保证高亮与声音同步。
///
/// 音频三层：服务端神经语音（本地缓存）→ 随包/热更新离线语音包 → 系统英语语音。
/// 支持后台播放、锁屏控制、倍速、A-B 复听与睡眠定时。
@MainActor
final class ListeningPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published private(set) var playing = false
    @Published private(set) var paused = false
    @Published private(set) var currentIndex = 0
    @Published private(set) var failure: String?
    @Published private(set) var speed: Double = 1.0
    @Published private(set) var repeatStart: Int?
    @Published private(set) var repeatEnd: Int?
    @Published private(set) var sleepRemaining: Int?
    var onPassageFinished: ((Bool) -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var loadTask: Task<Void, Never>?
    private var activeUtterance: AVSpeechUtterance?

    private static let speedKey = "fx.listening.speed"
    private var sentences: [String] = []
    private var continuous = false
    private var slow = false
    private var generation = 0
    private var sleepTimer: Timer?
    private var nowPlayingTitle = "英语精听"
    private var nowPlayingArtist = "学习助手"
    private var remoteConfigured = false

    override init() {
        super.init()
        // 默认 1.0×（合成音本身已经按常速标定），之后沿用用户上次选择的倍速。
        let saved = UserDefaults.standard.double(forKey: Self.speedKey)
        if saved > 0 {
            speed = min(1.5, max(0.5, saved))
        }
        synth.delegate = self
        configureRemoteCommands()
    }

    var progress: Double {
        guard !sentences.isEmpty else { return 0 }
        return min(1, (Double(currentIndex) + (playing ? 0.5 : 0)) / Double(sentences.count))
    }

    var speedText: String {
        String(format: "%.2g×", speed)
    }

    var repeatRangeText: String? {
        guard let start = repeatStart, let end = repeatEnd else { return nil }
        return "A-B \(start + 1)-\(end + 1) 句"
    }

    var sleepText: String? {
        guard let remaining = sleepRemaining else { return nil }
        return String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    // MARK: - 播放

    func speak(sentences: [String], startingAt index: Int = 0, continuous: Bool, slow: Bool) {
        stop()
        self.sentences = sentences
        self.continuous = continuous
        self.slow = slow
        failure = nil
        currentIndex = max(0, min(index, sentences.count - 1))
        guard !sentences.isEmpty else { return }
        playCurrent()
    }

    func speakOne(_ sentence: String, slow: Bool) {
        speak(sentences: [sentence], startingAt: 0, continuous: false, slow: slow)
    }

    func toggle(sentences: [String], index: Int, continuous: Bool, slow: Bool) {
        if playing {
            pause()
        } else if paused {
            resume()
        } else {
            speak(sentences: sentences, startingAt: index, continuous: continuous, slow: slow)
        }
    }

    func pause() {
        guard playing, !paused else { return }
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.pause()
        synth.pauseSpeaking(at: .immediate)
        paused = true
        playing = false
        refreshNowPlaying()
    }

    func resume() {
        guard paused else { return }
        configureSession()
        if let audioPlayer {
            audioPlayer.play()
        } else if activeUtterance != nil, synth.isPaused {
            synth.continueSpeaking()
        } else {
            paused = false
            playCurrent()
            return
        }
        paused = false
        playing = true
        refreshNowPlaying()
    }

    func stop() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synth.stopSpeaking(at: .immediate)
        activeUtterance = nil
        sentences = []
        playing = false
        paused = false
        failure = nil
        cancelSleepTimer()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// 切到别的句子或重听时保留 A-B 与速度设置。
    func jump(to index: Int) {
        guard !sentences.isEmpty else { return }
        currentIndex = max(0, min(index, sentences.count - 1))
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synth.stopSpeaking(at: .immediate)
        activeUtterance = nil
        playing = false
        paused = false
        playCurrent()
    }

    // MARK: - 倍速

    func setSpeed(_ value: Double) {
        let next = max(0.5, min(1.5, value))
        guard abs(next - speed) > 0.001 else { return }
        speed = next
        UserDefaults.standard.set(next, forKey: Self.speedKey)
        if playing || paused {
            restartCurrentSentence()
        }
    }

    // MARK: - A-B 复听

    func setRepeat(start: Int, end: Int) {
        guard !sentences.isEmpty else { return }
        let low = max(0, min(start, end))
        let high = min(sentences.count - 1, max(start, end))
        guard high > low else {
            failure = "A-B 至少跨两句。"
            return
        }
        repeatStart = low
        repeatEnd = high
        failure = nil
    }

    func clearRepeat() {
        repeatStart = nil
        repeatEnd = nil
    }

    // MARK: - 睡眠定时

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        sleepRemaining = minutes * 60
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard let remaining = self.sleepRemaining else { return }
                if remaining <= 1 {
                    self.sleepRemaining = nil
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    self.pauseOrStopForSleep()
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

    private func pauseOrStopForSleep() {
        if playing || paused {
            pause()
            failure = "睡眠定时已到，播放已暂停。"
        }
    }

    // MARK: - 锁屏信息

    func updateNowPlaying(title: String, artist: String) {
        nowPlayingTitle = title
        nowPlayingArtist = artist
        refreshNowPlaying()
    }

    private func refreshNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPMediaItemPropertyArtist: nowPlayingArtist,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentIndex),
            MPMediaItemPropertyPlaybackDuration: Double(max(1, sentences.count))
        ]
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        guard !remoteConfigured else { return }
        remoteConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.paused { self.resume() }
                else if !self.playing, !self.sentences.isEmpty { self.playCurrent() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.playing { self.pause() }
                else if self.paused { self.resume() }
                else if !self.sentences.isEmpty { self.playCurrent() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.sentences.isEmpty else { return }
                self.jump(to: self.currentIndex + 1)
            }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.sentences.isEmpty else { return }
                self.jump(to: self.currentIndex - 1)
            }
            return .success
        }
    }

    // MARK: - 三层取音

    private func playCurrent() {
        guard sentences.indices.contains(currentIndex) else { return }
        configureSession()
        playing = true
        paused = false

        let text = sentences[currentIndex]
        let token = generation
        audioPlayer?.stop()
        audioPlayer = nil
        synth.stopSpeaking(at: .immediate)
        activeUtterance = nil

        if let local = VoiceAudioService.shared.localClip(text: text, language: "en-US", style: .sentence),
           startAudio(file: local) {
            prefetchNext()
            refreshNowPlaying()
            return
        }

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let url = await VoiceAudioService.shared.resolve(text: text,
                                                             language: "en-US",
                                                             style: .sentence)
            guard let self, !Task.isCancelled, token == self.generation else { return }
            if let url, self.startAudio(file: url) {
                self.prefetchNext()
                self.refreshNowPlaying()
                return
            }
            self.startSystemSpeech(text, token: token)
        }
        refreshNowPlaying()
    }

    /// 预取下一句，减少连续播放时的句间等待。
    private func prefetchNext() {
        let next = currentIndex + 1
        guard sentences.indices.contains(next) else { return }
        VoiceAudioService.shared.prefetch(text: sentences[next], language: "en-US", style: .sentence)
    }

    @discardableResult
    private func startAudio(file: URL) -> Bool {
        do {
            let audio = try AVAudioPlayer(contentsOf: file)
            audio.enableRate = true
            let effective = min(1.5, max(0.5, speed * (slow ? 0.72 : 1.0)))
            audio.rate = Float(effective)
            audio.prepareToPlay()
            audio.delegate = self
            audioPlayer = audio
            activeUtterance = nil
            return audio.play()
        } catch {
            return false
        }
    }

    private func startSystemSpeech(_ text: String, token: Int) {
        guard token == generation, !paused else { return }
        configureSession()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice()
        utterance.rate = utteranceRate()
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        activeUtterance = utterance
        playing = true
        paused = false
        synth.speak(utterance)
        refreshNowPlaying()
    }

    private func restartCurrentSentence() {
        guard currentIndex < sentences.count else { return }
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        synth.stopSpeaking(at: .immediate)
        activeUtterance = nil
        playing = false
        paused = false
        playCurrent()
    }

    // MARK: - 回调

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.audioPlayer else { return }
            self.handleFinished()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard utterance === self.activeUtterance else { return }
            self.handleFinished()
        }
    }

    private func handleFinished() {
        guard playing || paused else { return }
        audioPlayer = nil
        activeUtterance = nil

        if paused {
            playing = false
            paused = false
            onPassageFinished?(false)
            refreshNowPlaying()
            return
        }
        guard continuous else {
            finishPassage(completed: false)
            return
        }
        if let start = repeatStart, let end = repeatEnd,
           currentIndex >= end, end < sentences.count {
            playing = false
            currentIndex = start
            scheduleNext(after: 0.18)
            return
        }
        guard currentIndex + 1 < sentences.count else {
            finishPassage(completed: true)
            return
        }
        playing = false
        currentIndex += 1
        scheduleNext(after: 0.18)
    }

    private func scheduleNext(after delay: TimeInterval) {
        let token = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled, token == self.generation, !self.paused else { return }
            self.playCurrent()
        }
    }

    private func finishPassage(completed: Bool) {
        playing = false
        paused = false
        currentIndex = min(currentIndex, max(0, sentences.count - 1))
        cancelSleepTimer()
        refreshNowPlaying()
        onPassageFinished?(completed)
    }

    // MARK: - 语音参数

    /// 绝对标定：英文常速目标 130–150 词/分，取 AVSpeech 默认常速 0.5 略偏慢的 0.45；
    /// 用户倍速档位仍按 0.5–1.5 在这个基准上缩放。
    private func utteranceRate() -> Float {
        let base = 0.45 * pow(Float(speed), 0.55)
        return min(1.0, max(0.4, slow ? base * 0.72 : base))
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
    }

    private func voice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("en-us") }
        let sorted = voices.sorted {
            let left = $0.quality == .enhanced ? 2 : ($0.quality == .premium ? 3 : 1)
            let right = $1.quality == .enhanced ? 2 : ($1.quality == .premium ? 3 : 1)
            return left > right
        }
        return sorted.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}