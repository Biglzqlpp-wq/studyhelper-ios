import Foundation

/// 小组件只需要「今天到期多少考点」，不为它创建完整的 ReviewStore。
@MainActor
enum ReviewWidgetReader {
    static func dueCount(store: LocalStore) -> Int {
        guard let raw = store.rawValue(forKey: ReviewStore.storageKey),
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let doc = try? JSONDecoder().decode(ReviewDocument.self, from: data) else {
            return 0
        }
        return ReviewEngine.dueTargets(doc, today: ReviewDate.key()).count
    }
}