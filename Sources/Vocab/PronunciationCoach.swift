import Foundation
import AVFoundation
import Speech

/// 跟读打分：录一句 → 系统语音识别 → 和目标词比对 → 给出明确结论。
///
/// - 优先设备端识别：`requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition`；
///   设备不支持离线模型时才退回联网识别，没网会明确告诉用户，不静默失败。
/// - 判定只做“读音”层面的近似：完全一致算「准」，差一个字母的长词也算「准」，
///   差得多但仍在可接受范围内算「偏差」，听不出来或差太远算「再试一次」。
/// - 录音与判定结果只写本机 Documents，不写会同步的存档，也不上传。
@MainActor
final class PronunciationCoach: ObservableObject {

    enum Verdict: String, Codable {
        case correct = "准"
        case close = "偏差"
        case retry = "再试一次"
    }

    enum Status: Equatable {
        case idle
        case preparing
        case recording
        case recognizing
        case done(Verdict, String)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var recordingURL: URL?
    /// 识别走的是设备端还是联网。
    @Published private(set) var usedOnDevice = false

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var operation = 0
    private var word: String = ""

    private let recordsURL = PronunciationCoach.supportDirectory
        .appendingPathComponent("pronunciation.json")
    private let recordingsDir = PronunciationCoach.supportDirectory
        .appendingPathComponent("recordings", isDirectory: true)

    private struct Record: Codable {
        var verdict: String
        var transcript: String
        var at: String
        var file: String
    }

    private var records: [String: Record] = [:]

    init() {
        records = Self.loadRecords(from: recordsURL)
    }

    // MARK: - 对外操作

    /// 切到某个词：重置状态，并找回这个词上次的录音。
    func prepare(for newWord: String) {
        operation += 1
        stopEverything()
        word = newWord
        status = .idle
        recordingURL = newWord.isEmpty ? nil : existingRecording(for: newWord)
    }

    /// 当前词上次的判定结果（本机留存）。
    func lastVerdict(for word: String) -> Verdict? {
        guard let raw = records[word.lowercased()]?.verdict else { return nil }
        return Verdict(rawValue: raw)
    }

    /// 开始录音。权限 / 设备能力不足会直接给出原因。
    func start() {
        guard !word.isEmpty else { return }
        switch status {
        case .preparing, .recording, .recognizing: return
        default: break
        }
        status = .preparing
        let token = operation
        SpeechPlayer.shared.stop()
        player?.stop()
        player = nil

        Task { @MainActor in
            guard token == operation else { return }
            guard await requestMicrophone() else {
                guard token == operation else { return }
                status = .failed("麦克风权限没开：跟读要录音。请到「设置 → 学习助手 → 麦克风」打开。")
                return
            }
            guard token == operation else { return }
            guard await requestSpeechRecognition() else {
                guard token == operation else { return }
                status = .failed("语音识别权限没开：要把你读的内容转成文字才能判断。请到「设置 → 学习助手 → 语音识别」打开。")
                return
            }
            guard token == operation else { return }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
                status = .failed("这台设备的系统里没有英语语音识别器。")
                return
            }
            let onDevice = recognizer.supportsOnDeviceRecognition
            if !onDevice && !recognizer.isAvailable {
                status = .failed("这台设备不支持离线识别，而且当前没有网络，暂时没法判断。可以先用「听标准音」跟读。")
                return
            }
            usedOnDevice = onDevice
            beginRecording()
        }
    }

    /// 停止录音并进入识别。
    func stop() {
        guard status == .recording, let recorder else { return }
        recorder.stop()
        self.recorder = nil

        let url = recorder.url
        let target = word
        let token = operation
        recordingURL = url
        deactivateSession()
        status = .recognizing
        recognize(url: url, target: target, operation: token)
    }

    /// 回放自己的录音。
    func playMine() {
        guard let url = recordingURL else { return }
        play(url: url)
    }

    /// 重新读一次：清掉当前结果。
    func retry() {
        operation += 1
        stopEverything()
        status = .idle
    }

    /// 离开页面时收尾。
    func cancel() {
        operation += 1
        stopEverything()
        status = .idle
    }

    // MARK: - 录音

    private func beginRecording() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            status = .failed("音频通道打开失败：\(error.localizedDescription)")
            return
        }

        try? FileManager.default.createDirectory(at: recordingsDir, withIntermediateDirectories: true)

        let stamp = Int(Date().timeIntervalSince1970)
        let rawSafe = word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == " " || $0 == "'" }
        let safe = String(rawSafe.prefix(48)).replacingOccurrences(of: " ", with: "_")
        let digest = word.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let url = recordingsDir.appendingPathComponent("\(safe)-\(digest)-\(stamp).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
        ]

        do {
            let rec = try AVAudioRecorder(url: url, settings: settings)
            guard rec.record() else {
                status = .failed("录音没能启动，可能是麦克风正被别的应用占用。")
                return
            }
            recorder = rec
            recordingURL = url
            status = .recording
        } catch {
            status = .failed("录音启动失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 识别

    private func recognize(url: URL, target: String, operation token: Int) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            status = .failed("这台设备的系统里没有英语语音识别器。")
            return
        }

        let onDevice = recognizer.supportsOnDeviceRecognition
        usedOnDevice = onDevice
        if !onDevice && !recognizer.isAvailable {
            status = .failed("这台设备不支持离线识别，而且当前没有网络，暂时没法判断。")
            return
        }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = onDevice
        request.contextualStrings = [target]

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, token == self.operation, case .recognizing = self.status else { return }
                if let result, result.isFinal {
                    self.finish(result.bestTranscription.formattedString, target: target)
                } else if let error {
                    self.status = .failed(Self.explain(error))
                }
            }
        }

        // 识别迟迟不回调时给个明确结论，避免一直卡在「正在识别」。
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, token == self.operation, case .recognizing = self.status else { return }
            self.status = .failed("识别超时：可能是没有网络，或麦克风没收到声音。可以再试一次。")
        }
    }

    private func finish(_ transcript: String, target: String) {
        let (verdict, spoken) = Self.judge(transcript: transcript, target: target)
        status = .done(verdict, spoken)
        save(verdict: verdict, transcript: spoken)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// 判定规则。
    ///
    /// 1. 识别文本归一化后按词切开，取和目标最接近的一个词算编辑距离。
    /// 2. 距离 0 → 准。
    /// 3. 距离 1 且目标长度 ≥ 6 → 准（长词里多/少一个字母，多数是口音或连读）。
    /// 4. 距离 ≤ max(2, 长度/3) → 偏差。
    /// 5. 没识别到内容，或距离更远 → 再试一次。
    static func judge(transcript: String, target: String) -> (Verdict, String) {
        let spoken = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = normalize(spoken).split(separator: " ").map(String.init)
        guard !tokens.isEmpty else {
            return (.retry, "没有识别到语音，靠近麦克风再读一遍。")
        }

        let goal = normalize(target)
        if goal.contains(" ") {
            // 短语词条（a can opener / chain store）整句比对，避免按单词切开后永远对不上。
            let distance = levenshtein(normalize(spoken), goal)
            if distance == 0 { return (.correct, spoken) }
            if distance <= max(2, goal.count / 4) { return (.close, spoken) }
            return (.retry, spoken)
        }

        var best = Int.max
        for token in tokens {
            best = min(best, levenshtein(token, goal))
        }

        if best == 0 { return (.correct, spoken) }
        if best == 1 && goal.count >= 6 { return (.correct, spoken) }
        if best <= max(2, goal.count / 3) { return (.close, spoken) }
        return (.retry, spoken)
    }

    private static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        var out = ""
        for ch in lowered {
            if ch.isLetter && ch.isASCII {
                out.append(ch)
            } else if ch == "'" {
                out.append(ch)
            } else if ch == " " || ch == "-" {
                out.append(" ")
            }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }

    // MARK: - 权限

    private func requestMicrophone() async -> Bool {
        if AVAudioApplication.shared.recordPermission == .granted { return true }
        return await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
    }

    private func requestSpeechRecognition() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        default:
            return await withCheckedContinuation { cont in
                SFSpeechRecognizer.requestAuthorization { status in
                    cont.resume(returning: status == .authorized)
                }
            }
        }
    }

    // MARK: - 播放 / 收尾

    private func play(url: URL) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio,
                                                           options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
        } catch {
            status = .failed("录音回放失败：\(error.localizedDescription)")
        }
    }

    private func stopEverything() {
        recorder?.stop()
        recorder = nil
        player?.stop()
        player = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        deactivateSession()
    }

    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func explain(_ error: Error) -> String {
        let text = error.localizedDescription
        let lower = text.lowercased()
        if lower.contains("no speech") || lower.contains("not recognize") {
            return "没听清：靠近麦克风、大声一点再读一遍。"
        }
        if lower.contains("network") || lower.contains("offline") || lower.contains("internet") {
            return "识别失败：当前网络不可用，而这台设备没有离线识别模型。"
        }
        return "识别失败：\(text) 可以再试一次。"
    }

    // MARK: - 本机留存

    private func existingRecording(for word: String) -> URL? {
        guard let record = records[word.lowercased()], !record.file.isEmpty else { return nil }
        let url = recordingsDir.appendingPathComponent(record.file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func save(verdict: Verdict, transcript: String) {
        let key = word.lowercased()
        guard let url = recordingURL else { return }
        let record = Record(verdict: verdict.rawValue,
                            transcript: transcript,
                            at: VocabDate.key(),
                            file: url.lastPathComponent)
        records[key] = record
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(records) {
            try? FileManager.default.createDirectory(at: Self.supportDirectory,
                                                    withIntermediateDirectories: true)
            try? data.write(to: recordsURL, options: .atomic)
        }
    }

    private static func loadRecords(from url: URL) -> [String: Record] {
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([String: Record].self, from: data) else {
            return [:]
        }
        return rows
    }

    private static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("StudyHelper", isDirectory: true)
    }
}
