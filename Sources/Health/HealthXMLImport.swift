import Foundation
import Combine

/// 健康 App 导出 XML 的兜底导入。
///
/// 约束：
/// - 导出文件可能上百 MB，必须流式解析，不能整体读进内存；
/// - 只取 `HKCategoryTypeIdentifierSleepAnalysis` 里 `asleep*` 的记录，
///   跳过 `inBed` / `awake`，否则时长会翻倍；
/// - 同一晚可能有手表和手机两份记录，按时间区间合并重叠部分再累加；
/// - 结果按「醒来那天」（endDate）归档，与 HealthKit 直读保持同一口径。

enum HealthXMLImportError: LocalizedError, Equatable {
    case cannotOpen
    case notXML
    case noSleepRecords
    case cancelled
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .cannotOpen:
            return "打不开这个文件。请回「文件」确认文件还在，或重新导出一次。"
        case .notXML:
            return "这不是健康 App 导出的 export.xml。若选的是「导出.zip」，请先在「文件」里解压，再选里面的 export.xml。"
        case .noSleepRecords:
            return "未识别到有效睡眠时长或原始评分。请检查导出范围和文件内容。"
        case .cancelled:
            return "已取消导入，没有写入任何数据。"
        case .parseFailed(let detail):
            return "解析中断：\(detail)"
        }
    }
}

struct ImportedSleepScore: Identifiable {
    struct Key: Hashable {
        let day: String
        let source: String
    }
    let id: Key
    let value: Double
}

struct HealthXMLImportSummary {
    let scores: [ImportedSleepScore]
    let days: [String: Double]     // yyyy-MM-dd -> 小时
    let sleepRecordCount: Int
    let totalRecords: Int
    let fileBytes: Int64
}

/// 跨线程取消标记。解析在后台跑，主线程点「取消」时置位。
final class ImportCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func reset() {
        lock.lock()
        value = false
        lock.unlock()
    }

    func clearSelection() {
        cancelFlag.cancel()
        pickedURL = nil
        scores = []
        summaryText = nil
        fileName = ""
        if !isBusy { phase = .idle }
    }

    func cancel() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

/// 纯解析器：不碰 UI、不碰 LocalStore，方便在后台线程跑。
enum SleepXMLImporter {
    static func parse(url: URL,
                      cancelFlag: ImportCancelFlag,
                      progress: @escaping (Double, Int, Int) -> Void) throws -> HealthXMLImportSummary {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        // zip 直接给人话提示，别让 XMLParser 抛一句天书。
        if let handle = try? FileHandle(forReadingFrom: url) {
            let head = (try? handle.read(upToCount: 4)) ?? Data()
            try? handle.close()
            if head.starts(with: [0x50, 0x4B]) { throw HealthXMLImportError.notXML }
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        guard let stream = InputStream(url: url) else { throw HealthXMLImportError.cannotOpen }
        stream.open()
        defer { stream.close() }

        let delegate = SleepXMLDelegate(expectedBytes: bytes,
                                        stream: stream,
                                        cancelFlag: cancelFlag,
                                        progress: progress)
        let parser = XMLParser(stream: stream)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        let ok = parser.parse()

        if delegate.aborted || cancelFlag.isCancelled { throw HealthXMLImportError.cancelled }
        if let error = delegate.parseError {
            throw HealthXMLImportError.parseFailed(error.localizedDescription)
        }
        guard ok else { throw HealthXMLImportError.notXML }
        let days = dailyHours(delegate.intervals) { delegate.day(for: $0) }
        let scores = delegate.scores
        guard !days.isEmpty || !scores.isEmpty else { throw HealthXMLImportError.noSleepRecords }
        guard !cancelFlag.isCancelled else { throw HealthXMLImportError.cancelled }

        progress(1, delegate.totalRecords, delegate.sleepRecords)
        return HealthXMLImportSummary(scores: scores, days: days,
                                      sleepRecordCount: delegate.sleepRecords,
                                      totalRecords: delegate.totalRecords,
                                      fileBytes: bytes)
    }

    /// 先合并手表和手机的重叠区间，再按醒来日分组，避免跨午夜时重复计算。
    static func dailyHours(_ intervals: [(Date, Date)], day: (Date) -> String) -> [String: Double] {
        let sorted = intervals.sorted { $0.0 < $1.0 }
        guard var (start, end) = sorted.first else { return [:] }
        var totals: [String: TimeInterval] = [:]
        for (next, finish) in sorted.dropFirst() {
            if next <= end {
                end = max(end, finish)
            } else {
                totals[day(end), default: 0] += end.timeIntervalSince(start)
                (start, end) = (next, finish)
            }
        }
        totals[day(end), default: 0] += end.timeIntervalSince(start)
        return totals.mapValues { ($0 / 360).rounded() / 10 }.filter { $0.value > 0 && $0.value <= 24 }
    }
}

private final class SleepXMLDelegate: NSObject, XMLParserDelegate {
    private let expectedBytes: Int64
    private let stream: InputStream
    private let cancelFlag: ImportCancelFlag
    private let progress: (Double, Int, Int) -> Void

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }()

    private let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private(set) var intervals: [(Date, Date)] = []
    private var observed: [ImportedSleepScore.Key: (stamp: Date, value: Double?)] = [:]
    var scores: [ImportedSleepScore] {
        observed.compactMap { key, item -> ImportedSleepScore? in
            guard let value = item.value else { return nil }
            return ImportedSleepScore(id: key, value: value)
        }.sorted {
            $0.id.day == $1.id.day ? $0.id.source < $1.id.source : $0.id.day > $1.id.day
        }
    }

    func day(for date: Date) -> String { dayFormatter.string(from: date) }

    // 仅识别文件显式提供的扩展字段。标准睡眠分期和自评精力都不作为评分。
    private func readScore(_ attributes: [String: String]) {
        guard let source = attributes["sourceName"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !source.isEmpty, source.count <= 200,
              let raw = attributes["value"], let value = Double(raw), (0...100).contains(value),
              ["", "count", "point", "points"].contains(attributes["unit"] ?? "") else { return }
        let keyDay: String
        let end = dateFormatter.date(from: attributes["endDate"] ?? "")
        if let end { keyDay = day(for: end) }
        else if let key = attributes["date"], let parsed = dayFormatter.date(from: key), day(for: parsed) == key {
            keyDay = key
        } else { return }
        let key = ImportedSleepScore.Key(day: keyDay, source: source)
        let stamp = dateFormatter.date(from: attributes["creationDate"] ?? "") ?? end ?? .distantPast
        if let old = observed[key], old.stamp >= stamp {
            // 同时刻的冲突值没有可靠的新旧次序，略过该条。
            if old.stamp == stamp && old.value != value { observed[key] = (stamp, nil) }
            return
        }
        observed[key] = (stamp, value)
    }
    private(set) var totalRecords = 0
    private(set) var sleepRecords = 0
    private(set) var aborted = false
    private(set) var parseError: Error?

    private var lastReport = Date.distantPast

    init(expectedBytes: Int64,
         stream: InputStream,
         cancelFlag: ImportCancelFlag,
         progress: @escaping (Double, Int, Int) -> Void) {
        self.expectedBytes = expectedBytes
        self.stream = stream
        self.cancelFlag = cancelFlag
        self.progress = progress
        super.init()
    }

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if cancelFlag.isCancelled {
            aborted = true
            parser.abortParsing()
            return
        }
        if elementName == "SleepScore" { readScore(attributeDict); return }
        guard elementName == "Record" else { return }
        totalRecords += 1

        let type = attributeDict["type"]
        if type == "SleepScore" || type == "AppleSleepScore" {
            readScore(attributeDict)
        } else if type == "HKCategoryTypeIdentifierSleepAnalysis" {
            let value = (attributeDict["value"] ?? "").lowercased()
            if value.hasPrefix("hkcategoryvaluesleepanalysisasleep") || value.hasPrefix("asleep"),
               let start = dateFormatter.date(from: attributeDict["startDate"] ?? ""),
               let end = dateFormatter.date(from: attributeDict["endDate"] ?? ""),
               end > start {
                sleepRecords += 1
                intervals.append((start, end))
            }
        }
        reportProgressIfNeeded()
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        if !aborted { self.parseError = parseError }
    }

    private func reportProgressIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastReport) > 0.25 else { return }
        lastReport = now
        reportProgress()
    }

    private func reportProgress() {
        let offset = (stream.property(forKey: .fileCurrentOffsetKey) as? NSNumber)?.int64Value ?? 0
        let ratio = expectedBytes > 0 ? min(0.99, Double(offset) / Double(expectedBytes)) : 0
        progress(ratio, totalRecords, sleepRecords)
    }
}

/// 主线程侧的导入状态机，HealthView 直接绑定。
@MainActor
final class HealthXMLImporter: ObservableObject {
    enum Phase: Equatable {
        case idle
        case ready
        case importing
        case finished
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var fileName: String = ""
    @Published private(set) var fileBytes: Int64 = 0
    @Published private(set) var progress: Double = 0
    @Published private(set) var parsedTotalRecords: Int = 0
    @Published private(set) var parsedSleepRecords: Int = 0
    @Published private(set) var scores: [ImportedSleepScore] = []
    @Published private(set) var summaryText: String?
    @Published private(set) var errorText: String?

    private let cancelFlag = ImportCancelFlag()
    private var pickedURL: URL?

    var isBusy: Bool { phase == .importing }
    var hasPickedFile: Bool { pickedURL != nil }

    var fileSizeText: String {
        guard fileBytes > 0 else { return "未知大小" }
        return ByteCountFormatter.string(fromByteCount: fileBytes, countStyle: .file)
    }

    func prepare(url: URL) {
        pickedURL = url
        fileName = url.lastPathComponent
        scores = []
        summaryText = nil
        errorText = nil
        progress = 0
        parsedTotalRecords = 0
        parsedSleepRecords = 0

        let didAccess = url.startAccessingSecurityScopedResource()
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        if didAccess { url.stopAccessingSecurityScopedResource() }
        fileBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        phase = .ready
    }

    func setPickerError(_ message: String) {
        pickedURL = nil
        phase = .failed
        errorText = "选文件失败：\(message)"
    }

    func clearSelection() {
        cancelFlag.cancel()
        pickedURL = nil
        scores = []
        summaryText = nil
        fileName = ""
        if !isBusy { phase = .idle }
    }

    func cancel() {
        cancelFlag.cancel()
    }

    func startImport(into store: LocalStore) async -> Bool {
        guard let url = pickedURL, phase != .importing else { return false }
        let owner = store.spaceID
        phase = .importing
        progress = 0
        parsedTotalRecords = 0
        parsedSleepRecords = 0
        scores = []
        summaryText = nil
        errorText = nil
        cancelFlag.reset()

        let flag = cancelFlag
        let result: Result<HealthXMLImportSummary, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let summary = try SleepXMLImporter.parse(url: url, cancelFlag: flag) { ratio, total, sleep in
                    Task { @MainActor [weak self] in
                        guard let self, self.phase == .importing else { return }
                        self.progress = ratio
                        self.parsedTotalRecords = total
                        self.parsedSleepRecords = sleep
                    }
                }
                return .success(summary)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let summary):
            guard owner == store.spaceID, !flag.isCancelled, !Task.isCancelled else {
                phase = .ready
                errorText = HealthXMLImportError.cancelled.localizedDescription
                return false
            }
            let count: Int
            do { count = try store.writeSleepDays(summary.days, source: "xml") }
            catch { phase = .failed; errorText = error.localizedDescription; return false }
            scores = summary.scores
            progress = 1
            parsedTotalRecords = summary.totalRecords
            parsedSleepRecords = summary.sleepRecordCount
            phase = .finished
            summaryText = summary.days.isEmpty ? "文件只有评分，没有可导入的睡眠时长。"
                : "识别 \(summary.days.count) 天睡眠，更新 \(count) 天。"
            return count > 0
        case .failure(let error):
            if let importError = error as? HealthXMLImportError, importError == .cancelled {
                phase = .ready
                errorText = importError.localizedDescription
            } else {
                phase = .failed
                errorText = error.localizedDescription
            }
            return false
        }
    }
}
