import AVFoundation
import Combine
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 白噪音

enum FocusAmbienceKind: String, CaseIterable, Identifiable {
    case rain
    case cafe
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rain: return "雨声"
        case .cafe: return "咖啡馆"
        case .library: return "图书馆"
        }
    }

    var subtitle: String {
        switch self {
        case .rain: return "细密雨点"
        case .cafe: return "低声人潮"
        case .library: return "翻书与安静"
        }
    }

    var icon: String {
        switch self {
        case .rain: return "cloud.rain"
        case .cafe: return "cup.and.saucer"
        case .library: return "books.vertical"
        }
    }
}

/// 离线程序化白噪音：不打包音频文件，不联网，三种环境都在本机合成。
@MainActor
final class FocusAmbiencePlayer: ObservableObject {
    static let shared = FocusAmbiencePlayer()

    @Published private(set) var playing: FocusAmbienceKind?
    @Published var volume: Double = 0.32 {
        didSet {
            engine.mainMixerNode.outputVolume = Float(max(0, min(1, volume)))
            UserDefaults.standard.set(volume, forKey: "fx.ambience.volume")
        }
    }

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private var renderDSP: AmbienceDSP?

    private init() {
        let saved = UserDefaults.standard.double(forKey: "fx.ambience.volume")
        if saved > 0 { volume = saved }
    }

    func toggle(_ kind: FocusAmbienceKind) {
        if playing == kind {
            stop()
        } else {
            play(kind)
        }
    }

    func play(_ kind: FocusAmbienceKind) {
        stop()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            playing = nil
            return
        }

        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        guard let format else { return }
        let dsp = AmbienceDSP(kind: kind)
        renderDSP = dsp

        let node = AVAudioSourceNode(format: format) { [dsp] _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = dsp.next()
                for buffer in buffers {
                    guard let data = buffer.mData else { continue }
                    data.assumingMemoryBound(to: Float.self)[frame] = sample
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = Float(max(0, min(1, volume)))
        do {
            try engine.start()
            source = node
            playing = kind
        } catch {
            engine.detach(node)
            playing = nil
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func stop() {
        guard playing != nil || source != nil else { return }
        engine.stop()
        if let source {
            engine.detach(source)
        }
        source = nil
        renderDSP = nil
        playing = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// 实时音频回调里只做算术，不加锁、不分配。对象只由音频线程读取；
/// 主线程停止引擎后才释放，不会与渲染回调并发修改。
private final class AmbienceDSP {
    let kind: FocusAmbienceKind
    private var seed: UInt64 = 0x9E3779B97F4A7C15
    private var low1: Float = 0
    private var low2: Float = 0
    private var brown: Float = 0
    private var phase: Float = 0
    private var rustle: Float = 0

    init(kind: FocusAmbienceKind) {
        self.kind = kind
    }

    func next() -> Float {
        let white = random()
        phase += 0.000_03
        if phase > 1 { phase -= 1 }

        switch kind {
        case .rain:
            low1 += (white - low1) * 0.12
            low2 += (low1 - low2) * 0.03
            let hiss = (white - low2) * 0.16
            // 稀疏雨滴：偶尔叠一个衰减脉冲。
            if abs(white) > 0.985 { rustle = 0.45 }
            rustle *= 0.996
            return (hiss + rustle * white * 0.22) * 0.9

        case .cafe:
            low1 += (white - low1) * 0.018
            low2 += (low1 - low2) * 0.006
            let murmur = low2 * 0.55
            let lfo = 0.72 + 0.28 * sin(phase * 2 * .pi)
            return murmur * lfo * 1.5

        case .library:
            brown = brown * 0.995 + white * 0.005
            low1 += (brown - low1) * 0.002
            if abs(white) > 0.995 { rustle = 0.35 }
            rustle *= 0.998
            return (low1 * 1.8 + rustle * white * 0.12) * 0.7
        }
    }

    private func random() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let value = Int32(truncatingIfNeeded: seed >> 33)
        return Float(value) / Float(Int32.max)
    }
}

/// 专注页的白噪音卡：三个离线环境 + 音量。
struct FocusAmbienceCard: View {
    @ObservedObject private var player = FocusAmbiencePlayer.shared

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    LSCardHeader(kicker: "AMBIENCE / 离线白噪音",
                                 tag: player.playing == nil ? "OFF" : "ON")
                    Spacer(minLength: 0)
                    if player.playing != nil {
                        Button {
                            player.stop()
                        } label: {
                            Text("停止")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                }

                HStack(spacing: DS.Spacing.tight) {
                    ForEach(FocusAmbienceKind.allCases) { kind in
                        Button {
                            player.toggle(kind)
                        } label: {
                            VStack(spacing: DS.Spacing.xs) {
                                Image(systemName: kind.icon)
                                    .font(DS.Typography.reading.weight(.light))
                                Text(kind.title)
                                    .font(DS.Typography.micro.weight(.semibold))
                                Text(kind.subtitle)
                                    .font(.system(size: 7))
                                    .foregroundStyle(DS.Palette.text5)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.sm)
                            .foregroundStyle(player.playing == kind ? DS.Palette.accent : DS.Palette.text3)
                            .background(player.playing == kind ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                            .overlay {
                                Rectangle().stroke(player.playing == kind ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                                   lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "speaker.wave.2")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text4)
                    Slider(value: $player.volume, in: 0...0.8)
                        .tint(DS.Palette.accent)
                    Text("\(Int(player.volume * 100))")
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 22, alignment: .trailing)
                }

                Text("声音在本机实时合成，不占网络也不带音频文件；锁屏后继续播放。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }
}

// MARK: - 每轮结束的休息提示

struct FocusBreakSuggestion: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let detail: String
}

struct FocusBreak: Identifiable, Equatable {
    let id = UUID()
    let completed: Bool
    let minutes: Int
    let subject: String

    let suggestions = [
        FocusBreakSuggestion(id: "eyes", icon: "eye",
                             title: "远眺 20 秒", detail: "看向 6 米外，让睫状肌松一下。"),
        FocusBreakSuggestion(id: "water", icon: "drop",
                             title: "喝水", detail: "小口喝几口，别等口渴。"),
        FocusBreakSuggestion(id: "move", icon: "figure.walk",
                             title: "起身活动", detail: "肩颈绕环 10 次，走两步。")
    ]
}

@MainActor
final class BreakReminderCenter: ObservableObject {
    static let shared = BreakReminderCenter()

    @Published var pending: FocusBreak?
    private var cancellable: AnyCancellable?

    private init() {
        cancellable = NotificationCenter.default
            .publisher(for: .focusSessionDidFinish)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self else { return }
                let completed = note.userInfo?["completed"] as? Bool ?? false
                let minutes = note.userInfo?["minutes"] as? Int ?? 0
                let subject = note.userInfo?["subject"] as? String ?? ""
                self.handle(completed: completed, minutes: minutes, subject: subject)
            }
    }

    private func handle(completed: Bool, minutes: Int, subject: String) {
        // 提前放弃不发休息提示；完成的这一轮才值得庆祝与休息。
        guard completed, minutes > 0 else { return }
        let info = FocusBreak(completed: completed, minutes: minutes, subject: subject)
        scheduleNotification(info)
        if UIApplication.shared.applicationState == .active {
            pending = info
        }
    }

    private func scheduleNotification(_ info: FocusBreak) {
        let content = UNMutableNotificationContent()
        content.title = "这一轮结束了"
        content.body = "\(info.subject.isEmpty ? "专注" : info.subject) · \(info.minutes) 分钟。远眺 20 秒、喝口水、起身活动一下。"
        content.sound = .default
        content.threadIdentifier = "focus"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "focus.break.\(info.id.uuidString)",
                                            content: content,
                                            trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    func dismiss() {
        pending = nil
    }
}

struct FocusBreakSheet: View {
    let info: FocusBreak
    let onClose: () -> Void
    @ObservedObject private var ambience = FocusAmbiencePlayer.shared

    var body: some View {
        LSPage(no: "02", en: "BREAK", title: "这一轮结束",
               subtitle: "先离开屏幕，再决定下一轮。",
               sideTop: "REST", sideBottom: "\(info.minutes) MIN", back: false) {

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "DONE / 完成", tag: info.subject.isEmpty ? "FOCUS" : info.subject)
                    Text("\(info.minutes) 分钟专注已结算。")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)

                    ForEach(info.suggestions) { item in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Image(systemName: item.icon)
                                .font(DS.Typography.small.weight(.medium))
                                .foregroundStyle(DS.Palette.accent)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(item.title)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text2)
                                Text(item.detail)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    ambience.stop()
                    onClose()
                } label: {
                    Text("休息一下").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())

                Button {
                    onClose()
                } label: {
                    Text("稍后").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            Text("休息时白噪音会自动停下；下一轮再开。若 App 在后台，这条提示会以本地通知出现。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
    }
}

/// 根视图上的休息提示遮罩；不用 sheet，避免和深链路由的 sheet 抢展示。
struct FocusBreakOverlay: View {
    let info: FocusBreak
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            FocusBreakSheet(info: info, onClose: onClose)
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.vertical, 40)
                .background(DS.Palette.canvas)
                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                .padding(DS.Spacing.lg)
        }
    }
}