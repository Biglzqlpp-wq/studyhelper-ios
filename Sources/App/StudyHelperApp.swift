import SwiftUI

@main
@MainActor
struct StudyHelperApp: App {
    @StateObject private var store: LocalStore
    @StateObject private var sync: SyncEngine
    @StateObject private var health: HealthStore
    @State private var launched = false

    init() {
        let store = LocalStore()
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: SyncEngine(store: store))
        _health = StateObject(wrappedValue: HealthStore(store: store))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // 主页先渲染，保证 2.72s 硬切当帧就有内容，不出现黑帧。
                RootTabView()
                    .environmentObject(store)
                    .environmentObject(sync)
                    .environmentObject(health)
                    .task {
                        store.bootstrap()
                        await sync.bootstrap()
                    }

                if !launched {
                    PRTSLaunchView(onFinish: { launched = true })
                        .ignoresSafeArea()
                        .zIndex(1)
                }
            }
        }
    }
}
