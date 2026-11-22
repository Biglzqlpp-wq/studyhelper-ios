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
            return "文件里没有睡眠记录。确认导出的是完整健康数据，且健康 App 里确实有睡眠记录。"
        case .cancelled:
            return "已取消导入，没有写入任何数据。"
        case .parseFailed(let detail):
            return "解析中断：\(detail)"
        }
    }
}

struct HealthXMLImportSummary {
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
        parser.delegate = delegate
        let ok = parser.parse()

        if delegate.aborted || cancelFlag.isCancelled { throw HealthXMLImportError.cancelled }
        if let error = delegate.parseError {
            throw HealthXMLImportError.parseFailed(error.localizedDescription)
        }
        guard ok else { throw HealthXMLImportError.notXML }
        guard delegate.sleepRecords > 0 else { throw HealthXMLImportError.noSleepRecords }

        var days: [String: Double] = [:]
        for (day, intervals) in delegate.intervals {
            let hours = mergedHours(intervals)
            if hours > 0 { days[day] = hours }
        }
        guard !days.isEmpty else { throw HealthXMLImportError.noSleepRecords }

        progress(1, delegate.totalRecords, delegate.sleepRecords)
        return HealthXMLImportSummary(days: days,
                                      sleepRecordCount: delegate.sleepRecords,
                                      totalRecords: delegate.totalRecords,
                                      fileBytes: bytes)
    }

    /// 合并重叠区间后求小时数（保留 1 位小数）。
    private static func mergedHours(_ intervals: [(Date, Date)]) -> Double {
        let sorted = intervals.sorted { $0.0 < $1.0 }
        guard let first = sorted.first else { return 0 }
        var total: TimeInterval = 0
        var currentStart = first.0
        var currentEnd = first.1
        for (start, end) in sorted.dropFirst() {
            if start <= currentEnd {
                currentEnd = max(currentEnd, end)
            } else {
                total += currentEnd.timeIntervalSince(currentStart)
                currentStart = start
                currentEnd = end
            }
        }
        total += currentEnd.timeIntervalSince(currentStart)
        return (total / 3600 * 10).rounded() / 10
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

    private(set) var intervals: [String: [(Date, Date)]] = [:]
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
        guard elementName == "Record" else { return }
        totalRecords += 1

        if attributeDict["type"] == "HKCategoryTypeIdentifierSleepAnalysis" {
            let value = (attributeDict["value"] ?? "").lowercased()
            if value.contains("asleep"),
               let start = dateFormatter.date(from: attributeDict["startDate"] ?? ""),
               let end = dateFormatter.date(from: attributeDict["endDate"] ?? ""),
               end > start {
                sleepRecords += 1
                // 记到「醒来那天」，与 HealthKit 直读一致。
                let day = dayFormatter.string(from: end)
                intervals[day, default: []].append((start, end))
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

    func cancel() {
        cancelFlag.cancel()
    }

    func startImport(into store: LocalStore) async {
        guard let url = pickedURL, phase != .importing else { return }
        phase = .importing
        progress = 0
        parsedTotalRecords = 0
        parsedSleepRecords = 0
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
            for (day, hours) in summary.days {
                store.writeSleep(date: day, hours: hours, source: "xml")
            }
            progress = 1
            parsedTotalRecords = summary.totalRecords
            parsedSleepRecords = summary.sleepRecordCount
            phase = .finished
            summaryText = "已导入 \(summary.days.count) 天睡眠数据（\(summary.sleepRecordCount) 条记录）。"
        case .failure(let error):
            if let importError = error as? HealthXMLImportError, importError == .cancelled {
                phase = .ready
                errorText = importError.localizedDescription
            } else {
                phase = .failed
                errorText = error.localizedDescription
            }
        }
    }
}
