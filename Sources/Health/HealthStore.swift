import Foundation
import Combine
import HealthKit

/// HealthKit 只读封装（P4 落地，当前为可编译骨架）。
///
/// 规则（见 04 文档）：
/// - 只申请 read，不写回健康 App（`toShare: []`）；
/// - 睡眠只累加 `asleep*`，跳过 `inBed` / `awake`，否则时长翻倍；
/// - iOS 不暴露「读权限是否已授予」，查询为空只能提示「无数据或未授权」；
/// - 结果落成与 Windows 同构的 `sleep-<空间>.json`（按账号分区）。
@MainActor
final class HealthStore: ObservableObject {
    @Published private(set) var authorizationNote: String = "未请求"
    @Published private(set) var sleepByDay: [SleepEntry] = []
    @Published private(set) var isAvailable: Bool = HKHealthStore.isHealthDataAvailable()
    @Published private(set) var lastError: String?
    @Published private(set) var isRefreshing = false

    private let health = HKHealthStore()
    private let local: LocalStore
    private var cancellables = Set<AnyCancellable>()

    init(store: LocalStore) {
        self.local = store
        self.sleepByDay = store.sleepEntries()
        // 登录/退出会切换存档空间，睡眠列表属于账号，必须重新读。
        local.$spaceID
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.sleepByDay = self.local.sleepEntries()
                }
            }
            .store(in: &cancellables)
    }

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(energy) }
        if let heart = HKObjectType.quantityType(forIdentifier: .heartRate) { types.insert(heart) }
        return types
    }

    // MARK: - 授权

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            authorizationNote = "此设备不支持健康数据"
            return
        }
        do {
            try await health.requestAuthorization(toShare: [], read: readTypes)
            authorizationNote = "已请求（iOS 不返回读权限状态）"
            await refreshSleep()
        } catch {
            authorizationNote = "请求失败"
            lastError = error.localizedDescription
        }
    }

    // MARK: - 睡眠

    func refreshSleep(days: Int = 7) async {
        guard !isRefreshing else { return }
        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        let calendar = Calendar.current
        let end = Date()
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else { return }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictEndDate)

        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType,
                                      predicate: predicate,
                                      limit: HKObjectQueryNoLimit,
                                      sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate,
                                                                         ascending: true)]) { _, result, _ in
                continuation.resume(returning: (result as? [HKCategorySample]) ?? [])
            }
            health.execute(query)
        }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue
        ]

        var sums: [String: TimeInterval] = [:]
        for sample in samples where asleepValues.contains(sample.value) {
            // TODO(P4)：同一晚可能同时有手表与手机两份，按 sourceRevision 去重后再累加。
            let day = TaskDate.dayKey(for: sample.endDate)
            sums[day, default: 0] += sample.endDate.timeIntervalSince(sample.startDate)
        }

        let existing = Dictionary(uniqueKeysWithValues: local.sleepEntries().map { ($0.date, $0.hours) })
        for (day, seconds) in sums {
            let hours = (seconds / 3600 * 10).rounded() / 10
            if existing[day] != hours {
                local.writeSleep(date: day, hours: hours, source: "healthkit")
            }
        }

        sleepByDay = local.sleepEntries()
        lastError = nil
    }

    /// XML 导入或外部写入后，把健康页的列表重新读一遍。
    func reloadLocal() {
        sleepByDay = local.sleepEntries()
    }
}
