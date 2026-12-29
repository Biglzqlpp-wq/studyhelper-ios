import AVFoundation
import MediaPlayer
import SwiftUI

// MARK: - #11 黑屏护眼「今日错因 3 分钟口播」+ AirPods 线控切题（复用 UIBackgroundModes: audio，0 新权限）

struct AudioBriefTrack: Identifiable, Equatable {
    let id = UUID()
    let category: String
    let title: String
    let spokenText: String
    var markedReplayTomorrow: Bool = false
}

@MainActor
final class AudioBriefPlayerEngine: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = AudioBriefPlayerEngine()

    @Published private(set) var tracks: [AudioBriefTrack] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false

    private let synthesizer = AVSpeechSynthesizer()
    private var remoteConfigured = false

    override private init() {
        super.init()
        synthesizer.delegate = self
    }

    func buildPlaylist(store: LocalStore) {
        var list: [AudioBriefTrack] = []

        // 1. 最近真实考后高频失因
        let reasons = ExamReviewV3Store.shared.topRecentReasons(limit: 4)
        for (idx, r) in reasons.enumerated() {
            list.append(AudioBriefTrack(
                category: "高频失因 #\(idx + 1)",
                title: "防坑提醒：\(r.tag)",
                spokenText: "第 \(idx + 1) 条高频失因提醒：\(r.tag)，近期已出现 \(r.count) 次。下次做同类题时，动笔前先停两秒检查这一项。"
            ))
        }

        // 2. 高频保命核心公式
        for entry in StudySpotlightIndexer.corePublicEntries.prefix(4) {
            list.append(AudioBriefTrack(
                category: "\(entry.subject)口诀",
                title: entry.title,
                spokenText: "\(entry.subject)核心口诀，\(entry.title)。\(entry.content)"
            ))
        }

        // 3. 闪电收件箱前 2 条待办记忆
        for item in InboxStore.items(store: store).prefix(2) {
            list.append(AudioBriefTrack(
                category: "闪电灵感回顾",
                title: String(item.text.prefix(16)),
                spokenText: "回顾你在闪电收件箱记下的一句话：\(item.text)"
            ))
        }

        tracks = list
        currentIndex = 0
    }

    func playCurrent() {
        guard tracks.indices.contains(currentIndex) else { return }
        configureAudioAndRemoteCommands()
        synthesizer.stopSpeaking(at: .immediate)
        let track = tracks[currentIndex]
        let utterance = AVSpeechUtterance(string: track.spokenText)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.48
        utterance.pitchMultiplier = 1.02
        isPlaying = true
        synthesizer.speak(utterance)
        updateNowPlayingInfo(track: track)
    }

    func togglePlayPause() {
        if synthesizer.isSpeaking {
            if synthesizer.isPaused {
                synthesizer.continueSpeaking()
                isPlaying = true
            } else {
                synthesizer.pauseSpeaking(at: .word)
                isPlaying = false
            }
        } else {
            playCurrent()
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isPlaying = false
    }

    func selectAndPlay(_ index: Int) {
        guard tracks.indices.contains(index) else { return }
        currentIndex = index
        playCurrent()
    }

    func nextTrack() {
        guard !tracks.isEmpty else { return }
        currentIndex = (currentIndex + 1) % tracks.count
        playCurrent()
    }

    func previousTrack() {
        guard !tracks.isEmpty else { return }
        currentIndex = (currentIndex - 1 + tracks.count) % tracks.count
        playCurrent()
    }

    func toggleReplayTomorrow(at idx: Int) {
        guard tracks.indices.contains(idx) else { return }
        tracks[idx].markedReplayTomorrow.toggle()
        if tracks[idx].markedReplayTomorrow {
            GlobalToastCenter.shared.show("已标记「明早再听一遍」")
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.isPlaying else { return }
            if self.currentIndex + 1 < self.tracks.count {
                self.currentIndex += 1
                self.playCurrent()
            } else {
                self.isPlaying = false
                GlobalToastCenter.shared.show("今日 3 分钟错因口播已完成，早点休息")
            }
        }
    }

    private func configureAudioAndRemoteCommands() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        guard !remoteConfigured else { return }
        remoteConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
    }

    private func updateNowPlayingInfo(track: AudioBriefTrack) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: "StudyHelper · \(track.category)",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }
}

struct AudioMistakeBriefSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var player = AudioBriefPlayerEngine.shared

    var body: some View {
        NavigationStack {
            LSPage(no: "AUDIO", en: "SLEEP BRIEF", title: "今日错因 3 分钟口播",
                   subtitle: "熄屏护眼盲听：支持锁屏控制与 AirPods 捏两下切下一条，0 Token 纯端侧朗读。",
                   sideTop: "\(player.tracks.count) 条", sideBottom: player.isPlaying ? "PLAYING" : "READY", back: false) {

                if player.tracks.indices.contains(player.currentIndex) {
                    let cur = player.tracks[player.currentIndex]
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(spacing: DS.Spacing.md) {
                            Text(cur.category.uppercased())
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.brass)
                            Text(cur.title)
                                .font(DS.Typography.heroTitle)
                                .foregroundStyle(DS.Palette.text1)
                                .multilineTextAlignment(.center)
                            Text(cur.spokenText)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)

                            HStack(spacing: DS.Spacing.md) {
                                Button {
                                    DSHaptics.tap()
                                    player.previousTrack()
                                } label: {
                                    Image(systemName: "backward.fill")
                                        .font(DS.Typography.reading)
                                        .frame(width: 52, height: 52)
                                }
                                .buttonStyle(LSButtonStyle(kind: .ghost))

                                Button {
                                    DSHaptics.tap()
                                    player.togglePlayPause()
                                } label: {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(DS.Typography.title)
                                        .frame(maxWidth: .infinity, minHeight: 52)
                                }
                                .buttonStyle(LSButtonStyle(kind: .primary))

                                Button {
                                    DSHaptics.tap()
                                    player.nextTrack()
                                } label: {
                                    Image(systemName: "forward.fill")
                                        .font(DS.Typography.reading)
                                        .frame(width: 52, height: 52)
                                }
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                            }
                            .padding(.top, DS.Spacing.tight)
                        }
                    }
                }

                LSSection(index: "01", title: "今晚播单（锁屏可听）", trailing: "\(player.tracks.count)")
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(Array(player.tracks.enumerated()), id: \.element.id) { idx, track in
                        HStack(spacing: DS.Spacing.control) {
                            Button {
                                DSHaptics.tap()
                                player.selectAndPlay(idx)
                            } label: {
                                HStack(spacing: DS.Spacing.control) {
                                    Image(systemName: idx == player.currentIndex && player.isPlaying ? "waveform" : "play.circle")
                                        .foregroundStyle(idx == player.currentIndex ? DS.Palette.brass : DS.Palette.text3)
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(track.title)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                            .lineLimit(1)
                                        Text(track.category)
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text3)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.toggleReplayTomorrow(at: idx)
                            } label: {
                                Image(systemName: track.markedReplayTomorrow ? "bookmark.fill" : "bookmark")
                                    .foregroundStyle(track.markedReplayTomorrow ? DS.Palette.success : DS.Palette.text4)
                                    .padding(DS.Spacing.tight)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(DS.Spacing.md)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(idx == player.currentIndex ? DS.Palette.brass.opacity(0.6) : DS.Palette.separator, lineWidth: 1))
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        player.stop()
                        dismiss()
                    }
                    .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .studyToneColorScheme()
        .onAppear {
            if player.tracks.isEmpty {
                player.buildPlaylist(store: store)
            }
        }
    }
}
