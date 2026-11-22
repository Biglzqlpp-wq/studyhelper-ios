import SwiftUI
import UIKit
import HealthKit

/// 最小 Hello App：验证签名链 + HealthKit entitlement。
/// 验收三件事：
/// 1. 计数器在杀进程后保留（UserDefaults 持久化）
/// 2. isHealthDataAvailable() 返回 true
/// 3. 点「请求健康授权」能弹出系统面板
@main
struct StudyHelperApp: App {
    var body: some Scene {
        WindowGroup {
            HelloView()
        }
    }
}

struct HelloView: View {
    @AppStorage("tapCount") private var tapCount = 0
    @State private var healthAvailable: Bool?
    @State private var authResult: String = "未请求"

    private let healthStore = HKHealthStore()

    var body: some View {
        NavigationStack {
            List {
                Section("持久化") {
                    HStack {
                        Text("计数")
                        Spacer()
                        Text("\(tapCount)")
                            .font(.title2.monospacedDigit())
                    }
                    Button("点我 +1") { tapCount += 1 }
                    Button("清零", role: .destructive) { tapCount = 0 }
                }

                Section("HealthKit") {
                    HStack {
                        Text("数据可用")
                        Spacer()
                        Text(healthText)
                            .foregroundStyle(healthAvailable == true ? .green : .secondary)
                    }
                    Button("检查/请求健康授权") { requestHealth() }
                    Text(authResult)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("环境") {
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "-")
                    LabeledContent("系统版本", value: UIDevice.current.systemVersion)
                }
            }
            .navigationTitle("StudyHelper Hello")
            .task { healthAvailable = HKHealthStore.isHealthDataAvailable() }
        }
    }

    private var healthText: String {
        switch healthAvailable {
        case .some(true): return "可用"
        case .some(false): return "不可用"
        case .none: return "检测中"
        }
    }

    private func requestHealth() {
        guard HKHealthStore.isHealthDataAvailable() else {
            authResult = "此设备不支持 HealthKit"
            return
        }
        guard let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
              let steps = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            authResult = "无法创建健康类型"
            return
        }

        healthStore.getRequestStatusForAuthorization(toShare: [], read: [sleep, steps]) { status, error in
            DispatchQueue.main.async {
                if let error {
                    authResult = "状态查询失败：\(error.localizedDescription)"
                    return
                }
                switch status {
                case .shouldRequest:
                    healthStore.requestAuthorization(toShare: [], read: [sleep, steps]) { ok, err in
                        DispatchQueue.main.async {
                            if let err {
                                authResult = "请求失败：\(err.localizedDescription)"
                            } else {
                                authResult = ok ? "已弹出授权面板（结果由系统决定）" : "未弹出"
                            }
                        }
                    }
                case .unnecessary:
                    authResult = "此前已询问过；iOS 不会再次弹窗"
                default:
                    authResult = "状态未知：\(status.rawValue)"
                }
            }
        }
    }
}
