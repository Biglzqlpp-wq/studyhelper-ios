import SwiftUI

/// 一条打包记录。服务端按旧→新存放，接口返回最新在前。
struct ChangelogEntry: Codable, Identifiable, Equatable {
    let version: String
    let build: String?
    let date: String?
    let items: [String]?

    var id: String { version + "#" + (build ?? "") }

    var itemList: [String] { items ?? [] }

    /// 构建号缺省或占位 `-` 时不显示。
    var buildLabel: String? {
        guard let build, !build.isEmpty, build != "-" else { return nil }
        return "BUILD " + build
    }
}

private struct ChangelogEnvelope: Codable {
    let ok: Bool?
    let count: Int?
    let entries: [ChangelogEntry]?
    let error: String?
}

/// 更新日志状态：先读本地缓存，再拉服务端；失败不清缓存、不崩，只给重试。
@MainActor
final class ChangelogStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var entries: [ChangelogEntry] = []
    @Published private(set) var errorText: String?
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var isFromCache = false

    private struct CacheFile: Codable {
        var fetchedAt: Date
        var entries: [ChangelogEntry]
    }

    private let fileURL: URL?

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var fetchedText: String? {
        guard let fetchedAt else { return nil }
        let prefix = isFromCache ? "离线缓存" : "上次获取"
        return prefix + " · " + Self.stamp.string(from: fetchedAt)
    }

    init() {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory,
                               in: .userDomainMask,
                               appropriateFor: nil,
                               create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = base.appendingPathComponent("StudyHelperChangelog", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("changelog.json")
        loadCache()
    }

    func refresh(using sync: SyncEngine, limit: Int = 50) async {
        guard phase != .loading else { return }
        phase = .loading
        errorText = nil

        guard let client = await sync.activeClient() else {
            phase = .failed
            errorText = entries.isEmpty
                ? "当前离线，且没有本地缓存。连上电脑后再试。"
                : "当前离线，下面显示上次缓存的内容。"
            isFromCache = !entries.isEmpty
            return
        }

        do {
            let data = try await client.changelog(limit: limit)
            let envelope = try JSONDecoder().decode(ChangelogEnvelope.self, from: data)
            if envelope.ok == false {
                throw APIError.server(envelope.error ?? "服务端返回失败")
            }
            let list = envelope.entries ?? []
            entries = list
            fetchedAt = Date()
            isFromCache = false
            phase = .loaded
            errorText = nil
            saveCache(list)
        } catch {
            phase = .failed
            errorText = Self.describe(error)
            isFromCache = !entries.isEmpty
        }
    }

    // MARK: - 缓存

    private func loadCache() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let cache = try? JSONDecoder().decode(CacheFile.self, from: data) else { return }
        entries = cache.entries
        fetchedAt = cache.fetchedAt
        isFromCache = true
        if !cache.entries.isEmpty { phase = .loaded }
    }

    private func saveCache(_ list: [ChangelogEntry]) {
        guard let fileURL, let at = fetchedAt,
              let data = try? JSONEncoder().encode(CacheFile(fetchedAt: at, entries: list)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "网络不可用或服务端未响应" }
        return ns.localizedDescription
    }
}

struct ChangelogPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = ChangelogStore()

    var body: some View {
        LSPage(no: "16", en: "CHANGELOG", title: "更新日志",
               subtitle: "每次打包留下了什么。",
               sideTop: "LOG", sideBottom: "v\(appVersion)") {

            LSSection(index: "01", title: "最近记录", trailing: "LOG")

            if let error = store.errorText {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text(error)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.warning)
                            .lineSpacing(3)
                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                Task { await store.refresh(using: sync) }
                            } label: {
                                Text("重试").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            if store.entries.isEmpty {
                if store.phase == .loading {
                    DSCard {
                        HStack(spacing: DS.Spacing.sm) {
                            ProgressView().controlSize(.mini)
                            Text("正在获取更新日志…")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                } else if store.errorText == nil {
                    DSCard {
                        Text("还没有打包记录。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
            } else {
                if let fetched = store.fetchedText {
                    HStack(spacing: DS.Spacing.tight) {
                        Text(fetched)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                        Spacer()
                        Button {
                            Task { await store.refresh(using: sync) }
                        } label: {
                            HStack(spacing: DS.Spacing.xs) {
                                Text("刷新")
                                if store.phase == .loading {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(store.phase == .loading)
                    }
                }

                ForEach(store.entries) { entry in
                    entryCard(entry)
                }
            }
        }
        .task { await store.refresh(using: sync) }
    }

    private func entryCard(_ entry: ChangelogEntry) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                    Text("v\(entry.version)")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    if let build = entry.buildLabel {
                        Text(build)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 8)
                    Text(entry.date ?? "-")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }

                ForEach(Array(entry.itemList.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Text("—")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.brass)
                        Text(item)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
    }
}
