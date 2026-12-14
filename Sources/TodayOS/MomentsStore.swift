import Foundation

/// 全局朋友圈动态仓库（供重构后的「我的」页面与「健康记录」三端联动共享）
@MainActor
final class MomentsStore: ObservableObject {
    static let shared = MomentsStore()
    static let storageKey = "todayos.moments.v1"

    @Published var posts: [MomentPost] = []

    private init() {
        loadLocal()
    }

    func loadLocal() {
        if let raw = UserDefaults.standard.string(forKey: Self.storageKey),
           let data = raw.data(using: .utf8),
           let arr = try? JSONDecoder().decode([MomentPost].self, from: data) {
            posts = arr.sorted { $0.createdAt > $1.createdAt }
        }
    }

    func saveLocal() {
        posts.sort { $0.createdAt > $1.createdAt }
        if let data = try? JSONEncoder().encode(posts),
           let str = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(str, forKey: Self.storageKey)
        }
        NotificationCenter.default.post(name: .momentsDidUpdate, object: nil)
    }

    func appendPost(_ post: MomentPost) {
        posts.insert(post, at: 0)
        saveLocal()
    }

    func toggleStar(id: String) {
        if let idx = posts.firstIndex(where: { $0.id == id }) {
            posts[idx].starred.toggle()
            posts[idx].updatedAt = ISO8601DateFormatter().string(from: Date())
            saveLocal()
        }
    }

    func deletePost(id: String) {
        posts.removeAll { $0.id == id }
        saveLocal()
    }

    func replaceAll(_ merged: [MomentPost]) {
        posts = merged.sorted { $0.createdAt > $1.createdAt }
        saveLocal()
    }
}
