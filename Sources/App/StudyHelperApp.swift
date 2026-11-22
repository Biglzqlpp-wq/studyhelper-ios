import SwiftUI

@main
@MainActor
struct StudyHelperApp: App {
    @StateObject private var store: LocalStore
    @StateObject private var sync: SyncEngine
    @StateObject private var health: HealthStore

    init() {
        let store = LocalStore()
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: SyncEngine(store: store))
        _health = StateObject(wrappedValue: HealthStore(store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environmentObject(sync)
                .environmentObject(health)
                .task {
                    store.bootstrap()
                    await sync.bootstrap()
                }
        }
    }
}
