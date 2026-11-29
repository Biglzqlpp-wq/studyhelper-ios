import Foundation
import AVFoundation
import MediaPlayer
import Combine

/// 逐句播放器：一次只合成一句，句末回调推进到下一句，保证高亮与声音同步。
/// 使用设备端英语语音，不依赖网络；支持后台播放、锁屏控制、倍速、A-B 复听与睡眠定时。
@MainActor
final class ListeningPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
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
    private static let speedKey = "fx.listening.speed"
    private var sentences: [String] = []
    private var activeUtterance: AVSpeechUtterance?
    private var continuous = false
    private var slow = false
    private var generation = 0
    private var sleepTimer: Timer?
    private var nowPlayingTitle = "英语精听"
    private var nowPlayingArtist = "学习助手"
    private var remoteConfigured = false

    override init() {
        super.init()
        // 默认 1.0×（合成音本身已经整体放慢），之后沿用用户上次选择的倍速。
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
        speakCurrent()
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
        synth.pauseSpeaking(at: .immediate)
        paused = true
        playing = false
        refreshNowPlaying()
    }

    func resume() {
        guard paused else { return }
        configureSession()
        synth.continueSpeaking()
        paused = false
        playing = true
        refreshNowPlaying()
    }

    func stop() {
        generation += 1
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
        synth.stopSpeaking(at: .immediate)
        playing = false
        paused = false
        speakCurrent()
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
                else if !self.playing, !self.sentences.isEmpty { self.speakCurrent() }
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
                else if !self.sentences.isEmpty { self.speakCurrent() }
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

    // MARK: - 内部

    private func speakCurrent() {
        guard currentIndex < sentences.count else { return }
        configureSession()
        let utterance = AVSpeechUtterance(string: sentences[currentIndex])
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
        synth.stopSpeaking(at: .immediate)
        playing = false
        paused = false
        speakCurrent()
    }

    private func utteranceRate() -> Float {
        // 绝对标定：英文常速目标 130–150 词/分，取 AVSpeech 默认常速 0.5 略偏慢的 0.45；
        // 用户倍速档位仍按 0.5–1.5 在这个基准上缩放。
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

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard utterance === self.activeUtterance, self.playing || self.paused else { return }
            if self.paused {
                self.playing = false
                self.paused = false
                self.onPassageFinished?(false)
                self.refreshNowPlaying()
                return
            }
            guard self.continuous else {
                self.finishPassage(completed: false)
                return
            }
            if let start = self.repeatStart, let end = self.repeatEnd,
               self.currentIndex >= end, end < self.sentences.count {
                self.playing = false
                self.currentIndex = start
                let token = self.generation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    guard token == self.generation, !self.paused else { return }
                    self.speakCurrent()
                }
                return
            }
            guard self.currentIndex + 1 < self.sentences.count else {
                self.finishPassage(completed: true)
                return
            }
            self.playing = false
            self.currentIndex += 1
            let nextToken = self.generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                guard nextToken == self.generation, !self.paused else { return }
                self.speakCurrent()
            }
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
}