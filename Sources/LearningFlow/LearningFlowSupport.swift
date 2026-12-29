import AVFoundation
import Speech
import SwiftUI
import UIKit

// =========================================================
// 学习流程 · 公共支撑
// 只放十项功能共用的日期、存档、录音识别、拍照与图片读写。
// 不引入新的网络接口，所有业务数据仍走 LocalStore 主存档。
// =========================================================

enum LFDate {
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    static func dayKey(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    static func dayKey(offset: Int, from date: Date = Date()) -> String {
        let next = Calendar.current.date(byAdding: .day, value: offset, to: date) ?? date
        return dayKey(next)
    }

    static func date(fromDayKey key: String) -> Date? {
        dayFormatter.date(from: key)
    }

    /// 周一 = 1 … 周日 = 7。
    static func weekday(_ date: Date = Date()) -> Int {
        let raw = Calendar.current.component(.weekday, from: date)
        return ((raw + 5) % 7) + 1
    }

    static func weekday(ofDayKey key: String) -> Int {
        guard let date = date(fromDayKey: key) else { return weekday() }
        return weekday(date)
    }

    static func weekdayName(_ index: Int) -> String {
        let safe = min(max(index, 1), 7)
        return "周" + weekdayNames[safe - 1]
    }

    /// 一天里的第几分钟（0…1439）。
    static func minuteOfDay(_ date: Date = Date()) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    static func timeText(_ minutes: Int) -> String {
        let safe = min(max(minutes, 0), 24 * 60)
        return String(format: "%02d:%02d", safe / 60, safe % 60)
    }

    /// 解析 8:00 / 08:00 / 8：00。
    static func parseTime(_ raw: String) -> Int? {
        let text = raw
            .replacingOccurrences(of: "：", with: ":")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    static func minuteText(_ minutes: Int) -> String {
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
        }
        return "\(max(0, minutes)) 分钟"
    }
}

/// 主存档里的 `ios.*` 扩展键读写。写完立即落盘，随同步上传。
@MainActor
enum LFStorage {
    static func value<T: Decodable>(_ type: T.Type, key: String, store: LocalStore) -> T? {
        guard let raw = store.rawValue(forKey: key),
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, key: String, store: LocalStore) {
        guard let data = try? JSONEncoder().encode(value),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        store.setRawValue(object, forKey: key)
    }

    static func rawArray(key: String, store: LocalStore) -> [[String: Any]] {
        store.rawValue(forKey: key) as? [[String: Any]] ?? []
    }
}

// MARK: - 录音 / 系统语音识别

/// 录音到本机文件，并可调用系统 Speech 做一次转写。
/// 优先设备端识别；设备没有离线模型时退回联网，失败原因显式返回。
@MainActor
final class LFAudioCapture: ObservableObject {
    enum Phase: Equatable {
        case idle
        case recording
        case transcribing
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startedAt: Date?
    @Published private(set) var lastURL: URL?
    @Published private(set) var transcript = ""
    @Published private(set) var lastError: String?
    @Published private(set) var usedOnDevice = false

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let directory: URL

    init(subdirectory: String) {
        directory = LFAudioCapture.documentsDirectory
            .appendingPathComponent(subdirectory, isDirectory: true)
    }

    // MARK: 录音

    func startRecording(name: String) async -> Bool {
        guard phase != .recording else { return true }
        stopPlayback()
        lastError = nil
        transcript = ""

        guard await Self.requestMicrophone() else {
            lastError = "麦克风权限没开：请到「设置 → 学习助手 → 麦克风」打开。"
            return false
        }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)

            let safe = name
                .filter { $0.isLetter || $0.isNumber || $0 == "-" }
                .prefix(36)
            let stamp = Int(Date().timeIntervalSince1970)
            let url = directory.appendingPathComponent("\(safe)-\(stamp).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            guard rec.record() else {
                lastError = "录音没能启动，可能是麦克风正被别的应用占用。"
                return false
            }
            recorder = rec
            startedAt = Date()
            lastURL = url
            phase = .recording
            return true
        } catch {
            lastError = "录音启动失败：\(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func stopRecording() -> URL? {
        guard let recorder else { return lastURL }
        recorder.stop()
        self.recorder = nil
        phase = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let url = lastURL
        lastURL = url
        return url
    }

    func cancelRecording() {
        recorder?.stop()
        recorder = nil
        phase = .idle
        startedAt = nil
        lastURL = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func recordedSeconds(now: Date = Date()) -> Int {
        guard let startedAt else { return 0 }
        return max(0, Int(now.timeIntervalSince(startedAt)))
    }

    // MARK: 转写

    func transcribe(_ url: URL, locale: String) async -> String {
        lastError = nil
        transcript = ""
        phase = .transcribing
        defer { phase = .idle }

        guard await Self.requestSpeech() else {
            lastError = "语音识别权限没开：请到「设置 → 学习助手 → 语音识别」打开。"
            return ""
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            lastError = "系统里没有 \(locale) 的语音识别器。"
            return ""
        }
        let onDevice = recognizer.supportsOnDeviceRecognition
        usedOnDevice = onDevice
        if !onDevice && !recognizer.isAvailable {
            lastError = "这台设备没有离线识别模型，而且当前没有网络。"
            return ""
        }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = onDevice

        let outcome: (String, String?) = await withCheckedContinuation { continuation in
            let gate = LFResumeGate()
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    if gate.close() {
                        continuation.resume(returning: (result.bestTranscription.formattedString, nil))
                    }
                } else if let error {
                    if gate.close() {
                        continuation.resume(returning: ("", error.localizedDescription))
                    }
                }
            }
            recognitionTask = task
            Task {
                try? await Task.sleep(nanoseconds: 18_000_000_000)
                if gate.close() {
                    continuation.resume(returning: ("", "识别超时：可以靠近麦克风再录一次。"))
                }
            }
        }
        recognitionTask?.cancel()
        recognitionTask = nil

        if let message = outcome.1 {
            lastError = Self.explain(message)
            return ""
        }
        transcript = outcome.0.trimmingCharacters(in: .whitespacesAndNewlines)
        if transcript.isEmpty {
            lastError = "没识别到语音，靠近麦克风、大声一点再试。"
        }
        return transcript
    }

    // MARK: 播放

    func play(_ url: URL) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            player?.stop()
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
        } catch {
            lastError = "回放失败：\(error.localizedDescription)"
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stopEverything() {
        stopRecording()
        stopPlayback()
        recognitionTask?.cancel()
        recognitionTask = nil
        phase = .idle
    }

    // MARK: 权限

    static func requestMicrophone() async -> Bool {
        if AVAudioApplication.shared.recordPermission == .granted { return true }
        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    static func requestSpeech() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        default:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }

    private static func explain(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("no speech") || lower.contains("not recognize") {
            return "没听清：靠近麦克风、大声一点再读一遍。"
        }
        if lower.contains("network") || lower.contains("offline") || lower.contains("internet") {
            return "识别失败：当前网络不可用，而这台设备没有离线识别模型。"
        }
        if raw.contains("超时") { return raw }
        return "识别失败：\(raw)"
    }

    nonisolated static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StudyHelper", isDirectory: true)
    }
}

/// 只允许第一次 resume，避免超时与识别回调同时触发。
private final class LFResumeGate {
    private let lock = NSLock()
    private var closed = false

    func close() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if closed { return false }
        closed = true
        return true
    }
}

// MARK: - 本机图片

@MainActor
enum LFImageStore {
    static var directory: URL {
        LFAudioCapture.documentsDirectory.appendingPathComponent("learning-flow-images",
                                                                isDirectory: true)
    }

    static func save(_ image: UIImage, id: String) -> String? {
        let maxSide: CGFloat = 1600
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)

        let renderer = UIGraphicsImageRenderer(size: target)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let data = scaled.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = id.replacingOccurrences(of: "/", with: "_") + ".jpg"
            try data.write(to: directory.appendingPathComponent(file), options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    static func url(_ file: String) -> URL {
        directory.appendingPathComponent(file)
    }

    static func load(_ file: String) -> UIImage? {
        guard !file.isEmpty, let data = try? Data(contentsOf: url(file)) else { return nil }
        return UIImage(data: data)
    }

    static func delete(_ file: String) {
        guard !file.isEmpty else { return }
        try? FileManager.default.removeItem(at: url(file))
    }
}

// MARK: - 系统相机

/// 相机取图。设备没有相机或权限被拒时返回 nil，调用方退回相册。
struct LFCameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = LFCameraPicker.isAvailable ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let parent: LFCameraPicker

        init(_ parent: LFCameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.image = info[.originalImage] as? UIImage
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - 通用小视图

/// 带说明的空态提示，和学习网格保持同一套视觉。
struct LFHint: View {
    let icon: String
    let title: String
    var message: String? = nil

    var body: some View {
        EmptyStateView(icon: icon, title: title, message: message)
    }
}

/// 分段选择条（等宽小按钮），用于 1/3/5 分钟、科目等轻量切换。
struct LFSegmented<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var selection: Item

    var body: some View {
        HStack(spacing: DS.Spacing.tight) {
            ForEach(items, id: \.self) { item in
                let active = item == selection
                Button {
                    selection = item
                } label: {
                    Text(title(item))
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(active ? .white : DS.Palette.text3)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.Spacing.sm)
                        .background(active ? DS.Palette.accent : DS.Palette.card3.opacity(0.4))
                        .overlay {
                            Rectangle().stroke(active ? DS.Palette.accent : DS.Palette.separator,
                                               lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }
}