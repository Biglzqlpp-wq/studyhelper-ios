import AVFoundation
import Foundation

/// 碎片复习的轻量朗读器：服务端缓存 / 离线语音包 → 系统语音。
/// 与精听播放器分开，是为了同时支持中英文、单词与整段材料，且不干扰精听进度。
@MainActor
final class FragmentVoice: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false

    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?
    private var token = UUID()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, language: String, style: VoiceStyle) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stop()
        let id = UUID()
        token = id
        speaking = true
        task = Task { [weak self] in
            let url = await VoiceAudioService.shared.resolve(text: trimmed,
                                                             language: language,
                                                             style: style)
            guard let self, !Task.isCancelled, self.token == id else { return }
            if let url, let audio = try? AVAudioPlayer(contentsOf: url) {
                audio.delegate = self
                audio.prepareToPlay()
                self.player = audio
                if audio.play() { return }
            }
            self.speakSystem(trimmed, language: language, style: style)
        }
    }

    func stop() {
        token = UUID()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        speaking = false
    }

    private func speakSystem(_ text: String, language: String, style: VoiceStyle) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(language: language)
        utterance.rate = style == .word ? 0.45 : 0.46
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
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

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.player = nil
            self.speaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.speaking = false
        }
    }
}