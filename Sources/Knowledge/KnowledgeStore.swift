import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - 考点数据层
// 只读复用服务端现有考点数据与 /api/kb/mastery，不在客户端另算掌握度公式。
// 网络失败时保留上一次缓存；BV 绑定与本机计时全部落在 LocalStore。

struct KnowledgeUnit: Identifiable {
    let name: String
    let points: [KnowledgePoint]
    var id: String { name }
}

struct KnowledgeHit: Identifiable {
    let subject: String
    let point: KnowledgePoint
    var id: String { subject + "|" + point.id }
}

@MainActor
final class KnowledgeStore: ObservableObject {
    static let pointsKey = "ios.knowledge.points"
    static let masteryKey = "ios.knowledge.mastery"
    static let bvKey = "ios.knowledge.bv"

    @Published private(set) var pointsBySubject: [String: [KnowledgePoint]] = [:]
    @Published private(set) var mastery: [String: KnowledgeMasteryEntry] = [:]
    @Published private(set) var bindings: [String: String] = [:]
    @Published private(set) var watch: [String: KnowledgeBVRecord] = [:]
    @Published private(set) var openMistakePoints: Set<String> = []
    @Published private(set) var cachedAt: String?
    @Published private(set) var masteryAt: String?
    @Published private(set) var refreshing = false
    /// 首次取数是否已经开始：首帧 .task 还没跑，用这个区分「还没取」和「取完是空」。
    @Published private(set) var started = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastReturnNote: String?
    @Published private(set) var dataVersion = 0

    private weak var localStore: LocalStore?
    private var prepared = false
    private var lastFetchAt: Date?
    private var observer: NSObjectProtocol?
    private var pendingBV: String?
    private var leftAt: Date?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleReturn() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: - 入口

    func prepare(store: LocalStore, sync: SyncEngine) async {
        localStore = store
        started = true
        if !prepared {
            prepared = true
            loadCaches(store: store)
            refreshMistakes(store: store)
        }
        if let last = lastFetchAt, Date().timeIntervalSince(last) < 60 {
            return
        }
        await refresh(store: store, sync: sync)
    }

    func refresh(store: LocalStore, sync: SyncEngine) async {
        if refreshing { return }
        refreshing = true
        lastError = nil
        defer { refreshing = false }

        guard let endpoint = await sync.examEndpoint() else {
            lastError = "没有连上服务，当前显示离线缓存。到「我的 → 设置」确认同步地址可达。"
            refreshMistakes(store: store)
            return
        }

        let api = KnowledgeAPI(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
        let fetched = await api.fetchAllSubjects()
        if !fetched.isEmpty {
            var merged = pointsBySubject
            for (subject, rows) in fetched where !rows.isEmpty {
                merged[subject] = rows
            }
            pointsBySubject = merged
            cachedAt = Self.stamp()
            savePoints(store: store)
        }

        if let map = await api.masteryMap() {
            mastery = map
            masteryAt = Self.stamp()
            saveMastery(store: store)
        }

        refreshMistakes(store: store)
        lastFetchAt = Date()
        dataVersion &+= 1

        if pointsBySubject.isEmpty {
            lastError = "服务端没有返回考点数据，稍后再试。"
        }
    }

    // MARK: - 查询

    var subjects: [String] {
        let known = KnowledgeSubject.allCases.map(\.rawValue)
        let extra = pointsBySubject.keys.filter { !known.contains($0) }.sorted()
        return known.filter { pointsBySubject[$0] != nil } + extra
    }

    var totalPoints: Int {
        pointsBySubject.values.reduce(0) { $0 + $1.count }
    }

    var emptyPoints: Int {
        pointsBySubject.values.reduce(0) { total, rows in
            total + rows.filter(\.isPendingQuestions).count
        }
    }

    var boundCount: Int { bindings.count }

    func points(for subject: String) -> [KnowledgePoint] {
        pointsBySubject[subject] ?? []
    }

    func units(for subject: String) -> [KnowledgeUnit] {
        var order: [String] = []
        var map: [String: [KnowledgePoint]] = [:]
        for point in points(for: subject) {
            let name = point.chapterName.isEmpty ? "未分单元" : point.chapterName
            if map[name] == nil { order.append(name) }
            map[name, default: []].append(point)
        }
        return order.map { KnowledgeUnit(name: $0, points: map[$0] ?? []) }
    }

    func point(subject: String, id: String) -> KnowledgePoint? {
        points(for: subject).first { $0.id == id }
    }

    func search(_ query: String) -> [KnowledgeHit] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        var hits: [KnowledgeHit] = []
        for subject in subjects {
            for point in points(for: subject)
            where point.name.localizedCaseInsensitiveContains(keyword)
                || point.chapterName.localizedCaseInsensitiveContains(keyword)
                || point.id.localizedCaseInsensitiveContains(keyword) {
                hits.append(KnowledgeHit(subject: subject, point: point))
            }
        }
        return hits
    }

    // MARK: - 掌握度

    /// 基础值直接读服务端作答记录推导的 mastery；错题未解决时最高压到 2。
    func masteryValue(subject: String, point: KnowledgePoint) -> Int {
        let code = KnowledgeSubject(rawValue: subject)?.serverCode ?? subject
        let key = point.id.contains(":") ? point.id : "\(code):\(point.id)"
        let base = mastery[key]?.v ?? 0
        if hasOpenMistake(subject: subject, pointName: point.name) {
            return min(base, KnowledgeMasteryLevel.doing.rawValue)
        }
        return max(0, min(3, base))
    }

    func masteryLevel(subject: String, point: KnowledgePoint) -> KnowledgeMasteryLevel {
        KnowledgeMasteryLevel(clamped: masteryValue(subject: subject, point: point))
    }

    func hasOpenMistake(subject: String, pointName: String) -> Bool {
        openMistakePoints.contains(Self.mistakeKey(subject: subject, name: pointName))
    }

    // MARK: - B 站

    func binding(for pointID: String) -> String? { bindings[pointID] }

    func bvList(for point: KnowledgePoint) -> [String] {
        var list: [String] = []
        if let bound = bindings[point.id] { list.append(bound) }
        for bv in point.bilibili where !list.contains(bv) { list.append(bv) }
        return list
    }

    func record(of bv: String) -> KnowledgeBVRecord? { watch[bv] }

    func totalSeconds(for point: KnowledgePoint) -> Double {
        bvList(for: point).reduce(0) { $0 + (watch[$1]?.seconds ?? 0) }
    }

    func bind(raw: String, to point: KnowledgePoint, store: LocalStore) -> String? {
        guard let bv = KnowledgeBV.normalize(raw) else { return nil }
        bindings[point.id] = bv
        saveBV(store)
        return bv
    }

    func unbind(pointID: String, store: LocalStore) {
        bindings.removeValue(forKey: pointID)
        saveBV(store)
    }

    func toggleWatched(bv: String, store: LocalStore) {
        var rec = watch[bv] ?? KnowledgeBVRecord(bv: bv, seconds: 0, watched: false, lastAt: Self.stamp())
        rec.watched.toggle()
        rec.lastAt = Self.stamp()
        watch[bv] = rec
        saveBV(store)
    }

    /// 点开视频时调用：App 进入后台后开始等回来，回来时把这段停留计给这个 BV。
    func markOpened(bv: String) {
        pendingBV = bv
        leftAt = Date()
        lastReturnNote = nil
    }

    func cancelPending() {
        pendingBV = nil
        leftAt = nil
    }

    func clearReturnNote() { lastReturnNote = nil }

    private func handleReturn() {
        guard let bv = pendingBV, let left = leftAt else { return }
        let seconds = min(max(0, Date().timeIntervalSince(left)), 4 * 3600)
        pendingBV = nil
        leftAt = nil
        guard seconds >= 2, let store = localStore else { return }

        var rec = watch[bv] ?? KnowledgeBVRecord(bv: bv, seconds: 0, watched: false, lastAt: Self.stamp())
        rec.seconds += seconds
        rec.lastAt = Self.stamp()
        watch[bv] = rec
        saveBV(store)
        lastReturnNote = "已记入本机观看时长 \(KnowledgeBV.durationText(seconds))"
        dataVersion &+= 1
    }

    // MARK: - 错题本（只读）

    private func refreshMistakes(store: LocalStore) {
        var open: Set<String> = []
        for record in ExamMistakeStore.records(from: store) where !record.mastered {
            open.insert(Self.mistakeKey(subject: record.subject, name: record.point))
        }
        openMistakePoints = open
    }

    private static func mistakeKey(subject: String, name: String) -> String {
        subject + "|" + name
    }

    // MARK: - 缓存读写

    private func loadCaches(store: LocalStore) {
        if let payload: KnowledgeCachePayload = Self.decode(store.rawValue(forKey: Self.pointsKey)) {
            pointsBySubject = payload.subjects
            cachedAt = payload.cachedAt
        }
        if let payload: KnowledgeMasteryPayload = Self.decode(store.rawValue(forKey: Self.masteryKey)) {
            mastery = payload.map
            masteryAt = payload.fetchedAt
        }
        if let cache: KnowledgeBVCache = Self.decode(store.rawValue(forKey: Self.bvKey)) {
            bindings = cache.bind
            watch = cache.watch
        }
        dataVersion &+= 1
    }

    private func savePoints(store: LocalStore) {
        let payload = KnowledgeCachePayload(cachedAt: cachedAt ?? Self.stamp(), subjects: pointsBySubject)
        Self.write(payload, to: store, key: Self.pointsKey)
    }

    private func saveMastery(store: LocalStore) {
        let payload = KnowledgeMasteryPayload(fetchedAt: masteryAt ?? Self.stamp(), map: mastery)
        Self.write(payload, to: store, key: Self.masteryKey)
    }

    private func saveBV(_ store: LocalStore) {
        Self.write(KnowledgeBVCache(bind: bindings, watch: watch), to: store, key: Self.bvKey)
    }

    private static func decode<T: Decodable>(_ raw: Any?) -> T? {
        guard let raw,
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T, to store: LocalStore, key: String) {
        guard let data = try? JSONEncoder().encode(value),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        store.setRawValue(object, forKey: key)
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: Date())
    }
}

// MARK: - 最小请求层

struct KnowledgeAPI: Sendable {
    let baseURL: URL
    let user: String
    let token: String

    func fetchAllSubjects() async -> [String: [KnowledgePoint]] {
        await withTaskGroup(of: (String, [KnowledgePoint]).self) { group in
            for subject in KnowledgeSubject.allCases {
                group.addTask {
                    let rows = (try? await self.points(subject: subject.rawValue)) ?? []
                    return (subject.rawValue, rows)
                }
            }
            var map: [String: [KnowledgePoint]] = [:]
            for await (subject, rows) in group {
                if rows.isEmpty { continue }
                map[subject] = rows
            }
            return map
        }
    }

    func points(subject: String) async throws -> [KnowledgePoint] {
        let data = try await get(path: "api/exam/points",
                                 query: [URLQueryItem(name: "subject", value: subject)])
        let response = try JSONDecoder().decode(PointsResponse.self, from: data)
        guard response.ok else {
            throw KnowledgeAPIError.server(response.error ?? "考点清单加载失败")
        }
        return response.points
    }

    /// 服务端规范存储是 { "<SUBJ>:<pointId>": { v, t } }；这里对包装层做容错。
    func masteryMap() async -> [String: KnowledgeMasteryEntry]? {
        guard let data = try? await get(path: "api/kb/mastery") else { return nil }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let root = (object["nodes"] as? [String: Any])
            ?? (object["mastery"] as? [String: Any])
            ?? (object["map"] as? [String: Any])
            ?? object
        var map: [String: KnowledgeMasteryEntry] = [:]
        for (key, value) in root {
            if key == "ok" || key == "error" || key == "rev" { continue }
            if let dict = value as? [String: Any], let level = Self.intValue(dict["v"]) {
                map[key] = KnowledgeMasteryEntry(v: level, t: dict["t"] as? String)
            } else if let level = Self.intValue(value) {
                map[key] = KnowledgeMasteryEntry(v: level, t: nil)
            }
        }
        return map.isEmpty ? nil : map
    }

    private func get(path: String, query: [URLQueryItem] = []) async throws -> Data {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base + "/" + clean) else {
            throw KnowledgeAPIError.badURL
        }
        components.queryItems = query + [URLQueryItem(name: "user", value: user)]
        guard let url = components.url else { throw KnowledgeAPIError.badURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        if !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw KnowledgeAPIError.badResponse
        }
        return data
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? Double { return Int(value) }
        if let value = raw as? String { return Int(value) }
        return nil
    }

    private struct PointsResponse: Decodable {
        let ok: Bool
        let points: [KnowledgePoint]
        let error: String?

        enum CodingKeys: String, CodingKey { case ok, points, error }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
            points = (try? c.decodeIfPresent([KnowledgePoint].self, forKey: .points)) ?? []
            error = try? c.decodeIfPresent(String.self, forKey: .error)
        }
    }
}

enum KnowledgeAPIError: LocalizedError {
    case badURL
    case badResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务地址不完整"
        case .badResponse: return "服务端响应异常"
        case .server(let message): return message
        }
    }
}
