import Foundation
import Combine

@MainActor
final class MomentsStore: ObservableObject {
    static let shared = MomentsStore()
    static let storageKey = "todayos.moments.v1"

    @Published private(set) var posts: [MomentPost] = []
    @Published private(set) var draft = ""
    @Published private(set) var activeSpace = ""
    @Published private(set) var loadError: String?
    private let defaults: UserDefaults
    private var postsKey: String { Self.storageKey + ".space." + activeSpace.lowercased() }
    private var draftKey: String { "todayos.moments.draft.v1." + activeSpace.lowercased() }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadLocal(from store: LocalStore) {
        loadLocal(spaceID: store.spaceID, legacy: store.rawValue(forKey: Self.storageKey))
    }

    func loadLocal(spaceID: String, legacy: Any?) {
        guard !spaceID.isEmpty else { return }
        if activeSpace == spaceID && loadError == nil && (defaults.object(forKey: postsKey) != nil || legacy == nil) { return }
        posts = []
        draft = ""
        activeSpace = spaceID
        loadError = nil
        draft = defaults.string(forKey: draftKey) ?? ""
        do {
            if let data = defaults.data(forKey: postsKey) {
                posts = try decode(data)
                return
            }
            guard defaults.object(forKey: postsKey) == nil else { throw CocoaError(.fileReadCorruptFile) }
            // 旧全局缓存没有账号。只认当前存档里能核对 ID 的动态，保留未认领原件。
            guard let legacy else { return }
            let data = try JSONSerialization.data(withJSONObject: legacy, options: .fragmentsAllowed)
            var migrated = try decode(data)
            if let raw = defaults.string(forKey: Self.storageKey),
               let old = try? decode(Data(raw.utf8)) {
                let byID = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
                migrated = migrated.map { post in
                    guard let cached = byID[post.id], cached.createdAt == post.createdAt else { return post }
                    return post.mergingRemote(cached)
                }
            }
            _ = save(migrated)
        } catch {
            loadError = "本机动态未能读取。已保留原件，请重新打开学习圈或从备份核对。"
        }
    }

    private func decode(_ data: Data) throws -> [MomentPost] {
        let array = try JSONDecoder().decode([MomentPost].self, from: data)
        guard Set(array.map(\.id)).count == array.count, !array.contains(where: { $0.id.isEmpty }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return array.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    private func save(_ value: [MomentPost]) -> Bool {
        guard loadError == nil, !activeSpace.isEmpty else { return false }
        let sorted = value.sorted { $0.createdAt > $1.createdAt }
        guard let data = try? JSONEncoder().encode(sorted) else {
            loadError = "本次修改未保存，请重新打开学习圈后再试。"
            return false
        }
        defaults.set(data, forKey: postsKey)
        posts = sorted
        NotificationCenter.default.post(name: .momentsDidUpdate, object: nil)
        return true
    }

    @discardableResult
    func appendPost(_ post: MomentPost, spaceID: String) -> Bool {
        guard activeSpace == spaceID, !posts.contains(where: { $0.id == post.id }) else { return false }
        return save([post] + posts)
    }

    func toggleStar(id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id }) else { return }
        var next = posts
        next[i].starred.toggle()
        next[i].updatedAt = MomentPost.timestamp(after: next[i].updatedAt)
        save(next)
    }

    func appendComment(_ text: String, id: String) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = posts.firstIndex(where: { $0.id == id }) else { return false }
        var next = posts
        next[i].comments = (next[i].comments ?? []) + [clean]
        next[i].updatedAt = MomentPost.timestamp(after: next[i].updatedAt)
        return save(next)
    }

    func deletePost(id: String) {
        save(posts.filter { $0.id != id })
    }

    // 网络请求期间可能又有发帖、追评或删除。只应用仍属于本空间的回执。
    func applySync(_ remote: [MomentPost], sent: [MomentPost], spaceID: String) {
        guard activeSpace == spaceID else { return }
        let original = Dictionary(uniqueKeysWithValues: sent.map { ($0.id, $0) })
        var result = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let currentIDs = Set(posts.map(\.id))
        for id in original.keys where !currentIDs.contains(id) { result[id] = nil }
        for item in posts where original[item.id] != item {
            if let other = result[item.id] {
                result[item.id] = item.mergingRemote(other)
            } else if original[item.id] == nil {
                result[item.id] = item
            }
        }
        save(Array(result.values))
    }

    @discardableResult
    func setDraft(_ text: String, spaceID: String) -> Bool {
        guard !spaceID.isEmpty, activeSpace == spaceID else { return false }
        if text.isEmpty { defaults.removeObject(forKey: draftKey) }
        else { defaults.set(text, forKey: draftKey) }
        draft = text
        return true
    }

    func appendExcerpt(_ text: String, spaceID: String) -> Bool {
        let excerpt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !excerpt.isEmpty else { return false }
        return setDraft(draft.isEmpty ? excerpt : draft + "\n\n" + excerpt, spaceID: spaceID)
    }
}
