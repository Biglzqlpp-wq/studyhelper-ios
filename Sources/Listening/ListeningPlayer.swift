import Foundation
import AVFoundation
import Combine

/// 逐句播放器：一次只合成一句，句末回调推进到下一句，保证高亮与声音同步。
/// 使用设备端英语语音，不依赖网络；录音跟读前由页面主动停止。
@MainActor
final class ListeningPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var playing = false
    @Published private(set) var paused = false
    @Published private(set) var currentIndex = 0
    @Published private(set) var failure: String?
    var onPassageFinished: ((Bool) -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var sentences: [String] = []
    private var activeUtterance: AVSpeechUtterance?
    private var continuous = false
    private var rate: Float = 0.86
    private var generation = 0

    override init() {
        super.init()
        synth.delegate = self
    }

    var progress: Double {
        guard !sentences.isEmpty else { return 0 }
        return min(1, Double(currentIndex + (playing ? 0.5 : 0)) / Double(sentences.count))
    }

    func speak(sentences: [String], startingAt index: Int = 0, continuous: Bool, slow: Bool) {
        stop()
        self.sentences = sentences
        self.continuous = continuous
        self.rate = slow ? 0.62 : 0.86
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
    }

    func resume() {
        guard paused else { return }
        configureSession()
        synth.continueSpeaking()
        paused = false
        playing = true
    }

    func stop() {
        generation += 1
        synth.stopSpeaking(at: .immediate)
        activeUtterance = nil
        sentences = []
        playing = false
        paused = false
        failure = nil
    }

    private func speakCurrent() {
        guard currentIndex < sentences.count else { return }
        configureSession()
        let utterance = AVSpeechUtterance(string: sentences[currentIndex])
        utterance.voice = voice()
        utterance.rate = rate
        utterance.pitch = 1.0
        utterance.volume = 1.0
        activeUtterance = utterance
        playing = true
        paused = false
        synth.speak(utterance)
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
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
            guard self.continuous, self.currentIndex + 1 < self.sentences.count else {
                self.playing = false
                self.paused = false
                self.currentIndex = min(self.currentIndex, max(0, self.sentences.count - 1))
                self.onPassageFinished?(self.continuous)
                return
            }
            self.playing = false
            self.currentIndex += 1
            let nextToken = self.generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                guard nextToken == self.generation else { return }
                self.speakCurrent()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFail utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard utterance === self.activeUtterance else { return }
            self.playing = false
            self.paused = false
            self.failure = "这句没有播放成功，可以点重听。"
        }
    }
}
