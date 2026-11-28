import Foundation

/// 系统集成的本地开关。全部落在 UserDefaults，不随学习存档同步。
enum SystemIntegrationKey {
    static let followSystemFocus = "fx.system.followFocus"
    static let filterNotifications = "fx.system.filterNotifications"
    static let defaultFocusMinutes = "fx.focus.defaultMinutes"
    static let systemFocusMinutes = "fx.focus.systemFocusMinutes"
    static let privacyLock = "fx.privacy.enabled"
    static let privacyGrace = "fx.privacy.graceSeconds"

    static let briefDailyEnabled = "fx.brief.daily"
    static let briefWeeklyEnabled = "fx.brief.weekly"
    static let briefDailyTime = "fx.brief.dailyTime"
    static let briefWeeklyTime = "fx.brief.weeklyTime"
    static let briefWeeklyWeekday = "fx.brief.weeklyWeekday"
}

enum SystemIntegrationSettings {
    private static var defaults: UserDefaults { .standard }

    static var followSystemFocus: Bool {
        get { defaults.bool(forKey: SystemIntegrationKey.followSystemFocus) }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.followSystemFocus) }
    }

    static var filterNotifications: Bool {
        get {
            if defaults.object(forKey: SystemIntegrationKey.filterNotifications) == nil { return true }
            return defaults.bool(forKey: SystemIntegrationKey.filterNotifications)
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.filterNotifications) }
    }

    static var defaultFocusMinutes: Int {
        get {
            let value = defaults.integer(forKey: SystemIntegrationKey.defaultFocusMinutes)
            return value > 0 ? value : 25
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.defaultFocusMinutes) }
    }

    static var systemFocusMinutes: Int {
        get {
            let value = defaults.integer(forKey: SystemIntegrationKey.systemFocusMinutes)
            return value > 0 ? value : 45
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.systemFocusMinutes) }
    }

    /// 进入专注页时的默认时长：系统专注模式开着时用更长的方案。
    static var initialFocusMinutes: Int {
        SystemDND.isActive ? systemFocusMinutes : defaultFocusMinutes
    }

    static var privacyEnabled: Bool {
        get { defaults.bool(forKey: SystemIntegrationKey.privacyLock) }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.privacyLock) }
    }

    static var privacyGraceSeconds: Int {
        get {
            let value = defaults.integer(forKey: SystemIntegrationKey.privacyGrace)
            return value >= 0 ? value : 15
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.privacyGrace) }
    }

    static var briefDailyEnabled: Bool {
        get {
            if defaults.object(forKey: SystemIntegrationKey.briefDailyEnabled) == nil { return true }
            return defaults.bool(forKey: SystemIntegrationKey.briefDailyEnabled)
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.briefDailyEnabled) }
    }

    static var briefWeeklyEnabled: Bool {
        get {
            if defaults.object(forKey: SystemIntegrationKey.briefWeeklyEnabled) == nil { return true }
            return defaults.bool(forKey: SystemIntegrationKey.briefWeeklyEnabled)
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.briefWeeklyEnabled) }
    }

    static var briefDailyTime: String {
        get { defaults.string(forKey: SystemIntegrationKey.briefDailyTime) ?? "21:30" }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.briefDailyTime) }
    }

    static var briefWeeklyTime: String {
        get { defaults.string(forKey: SystemIntegrationKey.briefWeeklyTime) ?? "20:00" }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.briefWeeklyTime) }
    }

    /// 1 = 周日。默认周日晚上做一周收口。
    static var briefWeeklyWeekday: Int {
        get {
            let value = defaults.integer(forKey: SystemIntegrationKey.briefWeeklyWeekday)
            return (1...7).contains(value) ? value : 1
        }
        set { defaults.set(newValue, forKey: SystemIntegrationKey.briefWeeklyWeekday) }
    }

    static func minutes(from text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }
}