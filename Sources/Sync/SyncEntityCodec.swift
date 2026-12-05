import Foundation
import CryptoKit

/// 主存档 ↔ 同步实体的拆分与回填。
///
/// 规则见方案 3.1：实体 key 必须稳定（任务键、错题 id、完成记录哈希），
/// 不用数组下标；未知顶层字段一律进 `kv/*`，回填时原样保留。
enum SyncEntityCodec {

    // MARK: - 拆分

    static func split(root: [String: Any]) -> [String: SyncEntityData] {
        var out: [String: SyncEntityData] = [:]

        func put(_ key: String, _ value: Any) {
            let encoded = key
            guard !encoded.isEmpty else { return }
            out[encoded] = SyncEntityData(key: encoded, data: SyncJSONValue.from(value))
        }

        if let plan = root["计划"] as? [String: Any] {
            if let name = plan["计划名称"] {
                put("plan.name", name)
            }
            if let tasks = plan["任务"] as? [[String: Any]] {
                for task in tasks {
                    put("plan.task/" + encodeComponent(taskKey(task)), task)
                }
            }
        }

        if let states = root["任务状态"] as? [String: Any] {
            for (id, value) in states {
                put("task.state/" + encodeComponent(id), value)
            }
        }

        if let timers = root["任务计时"] as? [String: Any] {
            for (id, value) in timers {
                put("task.timer/" + encodeComponent(id), value)
            }
        }

        if let records = root["完成记录"] as? [[String: Any]] {
            for record in records {
                put("record/" + encodeComponent(recordID(record)), record)
            }
        }

        if let mistakes = root["错题本"] as? [[String: Any]] {
            for mistake in mistakes {
                put("mistake/" + encodeComponent(mistakeID(mistake)), mistake)
            }
        }

        if let longterms = root["长期任务"] as? [[String: Any]] {
            for item in longterms {
                put("longterm/" + encodeComponent(itemID(item)), item)
            }
        }

        if let deleted = root["已删除错题"] {
            put("kv/mistake.deleted", deleted)
        }

        for (key, value) in root where key.hasPrefix("ios.") {
            let sub = String(key.dropFirst("ios.".count))
            splitIOS(sub, value, into: &out)
        }
        if let nested = root["ios"] as? [String: Any] {
            for (sub, value) in nested {
                splitIOS(sub, value, into: &out)
            }
        }

        for (key, value) in root where !isSpecialTopLevel(key) {
            put("kv/" + encodeComponent(key), value)
        }

        return out
    }

    private static func splitIOS(_ sub: String, _ value: Any, into out: inout [String: SyncEntityData]) {
        guard !sub.isEmpty else { return }
        let base = "ios/" + encodeComponent(sub)
        if let dict = value as? [String: Any], !dict.isEmpty {
            for (child, childValue) in dict {
                let key = base + "/" + encodeComponent(child)
                out[key] = SyncEntityData(key: key, data: SyncJSONValue.from(childValue))
            }
        } else {
            out[base] = SyncEntityData(key: base, data: SyncJSONValue.from(value))
        }
    }

    // MARK: - 回填

    /// 把服务端实体合并进主存档：新增/覆盖 + 墓碑删除；数组按确定性顺序重排。
    static func apply(entities: [SyncEntity], to root: [String: Any]) -> [String: Any] {
        guard !entities.isEmpty else { return root }
        var result = root

        var plan = result["计划"] as? [String: Any] ?? [:]
        var tasks = plan["任务"] as? [[String: Any]] ?? []
        var touchedPlanName = false
        var touchedTasks = false

        var states = result["任务状态"] as? [String: Any] ?? [:]
        var touchedStates = false
        var timers = result["任务计时"] as? [String: Any] ?? [:]
        var touchedTimers = false

        var records = result["完成记录"] as? [[String: Any]] ?? []
        var touchedRecords = false
        var mistakes = result["错题本"] as? [[String: Any]] ?? []
        var touchedMistakes = false
        var longterms = result["长期任务"] as? [[String: Any]] ?? []
        var touchedLongterms = false

        var taskIndex: [String: Int] = [:]
        for (index, task) in tasks.enumerated() {
            taskIndex[encodeComponent(taskKey(task))] = index
        }

        for entity in entities {
            let key = entity.key
            let value = entity.deleted ? nil : entity.data.anyValue

            if key == "plan.name" {
                if let value {
                    plan["计划名称"] = value
                    touchedPlanName = true
                }
                continue
            }

            if key.hasPrefix("plan.task/") {
                let encoded = String(key.dropFirst("plan.task/".count))
                touchedTasks = true
                if entity.deleted {
                    if let index = taskIndex[encoded] {
                        tasks[index] = ["__deleted__": true]
                    }
                } else if var dict = value as? [String: Any] {
                    if let index = taskIndex[encoded] {
                        let existing = tasks[index]
                        if TaskIdentityHelper.normalizedUUID(dict["id"] as? String) == nil,
                           let localID = TaskIdentityHelper.normalizedUUID(existing["id"] as? String) {
                            dict["id"] = localID
                        }
                        let mergedRefs = TaskIdentityHelper.mergedLegacyRefs(
                            (existing["legacyRefs"] as? [String] ?? []) + (dict["legacyRefs"] as? [String] ?? []),
                            currentKey: taskKey(dict)
                        )
                        if !mergedRefs.isEmpty {
                            dict["legacyRefs"] = mergedRefs
                        }
                        tasks[index] = dict
                    } else {
                        taskIndex[encoded] = tasks.count
                        tasks.append(dict)
                    }
                }
                continue
            }

            if key.hasPrefix("task.state/") {
                let id = decodeComponent(String(key.dropFirst("task.state/".count)))
                touchedStates = true
                if entity.deleted { states.removeValue(forKey: id) } else if let value { states[id] = value }
                continue
            }

            if key.hasPrefix("task.timer/") {
                let id = decodeComponent(String(key.dropFirst("task.timer/".count)))
                touchedTimers = true
                if entity.deleted { timers.removeValue(forKey: id) } else if let value { timers[id] = value }
                continue
            }

            if key.hasPrefix("record/") {
                let id = decodeComponent(String(key.dropFirst("record/".count)))
                touchedRecords = true
                if entity.deleted {
                    records.removeAll { recordID($0) == id }
                } else if let dict = value as? [String: Any] {
                    records.removeAll { recordID($0) == id }
                    records.append(dict)
                }
                continue
            }

            if key.hasPrefix("mistake/") {
                let id = decodeComponent(String(key.dropFirst("mistake/".count)))
                touchedMistakes = true
                if entity.deleted {
                    mistakes.removeAll { mistakeID($0) == id }
                } else if let dict = value as? [String: Any] {
                    mistakes.removeAll { mistakeID($0) == id }
                    mistakes.append(dict)
                }
                continue
            }

            if key.hasPrefix("longterm/") {
                let id = decodeComponent(String(key.dropFirst("longterm/".count)))
                touchedLongterms = true
                if entity.deleted {
                    longterms.removeAll { itemID($0) == id }
                } else if let dict = value as? [String: Any] {
                    longterms.removeAll { itemID($0) == id }
                    longterms.append(dict)
                }
                continue
            }

            if key == "kv/mistake.deleted" {
                if let value {
                    result["已删除错题"] = value
                } else {
                    result.removeValue(forKey: "已删除错题")
                }
                continue
            }

            if key.hasPrefix("kv/") {
                let original = decodeComponent(String(key.dropFirst("kv/".count)))
                if entity.deleted {
                    result.removeValue(forKey: original)
                } else if let value {
                    result[original] = value
                }
                continue
            }

            if key.hasPrefix("ios/") {
                let parts = key.split(separator: "/", omittingEmptySubsequences: false)
                if parts.count >= 3 {
                    let sub = decodeComponent(String(parts[1]))
                    let child = decodeComponent(String(parts[2]))
                    writeIOSChild(sub, child, value: value, into: &result)
                } else if parts.count == 2 {
                    let sub = decodeComponent(String(parts[1]))
                    writeIOSWhole(sub, value: value, into: &result)
                }
                continue
            }
        }

        if touchedTasks {
            tasks.removeAll { ($0["__deleted__"] as? Bool) == true }
            tasks.sort(by: taskSort)
            plan["任务"] = tasks
        }
        if touchedPlanName || touchedTasks {
            result["计划"] = plan
        }
        if touchedStates { result["任务状态"] = states }
        if touchedTimers { result["任务计时"] = timers }

        if touchedRecords {
            records.sort(by: recordSort)
            result["完成记录"] = records
        }
        if touchedMistakes {
            mistakes.sort(by: mistakeSort)
            result["错题本"] = mistakes
        }
        if touchedLongterms {
            longterms.sort(by: itemSort)
            result["长期任务"] = longterms
        }

        return result
    }

    // MARK: - ios 子树

    private static func writeIOSChild(_ sub: String, _ child: String, value: Any?, into result: inout [String: Any]) {
        let flatKey = "ios." + sub
        if result[flatKey] != nil {
            var map = result[flatKey] as? [String: Any] ?? [:]
            if let value { map[child] = value } else { map.removeValue(forKey: child) }
            result[flatKey] = map
            return
        }
        if var nested = result["ios"] as? [String: Any], let existing = nested[sub] as? [String: Any] {
            var map = existing
            if let value { map[child] = value } else { map.removeValue(forKey: child) }
            nested[sub] = map
            result["ios"] = nested
            return
        }
        var map: [String: Any] = [:]
        if let value { map[child] = value }
        result[flatKey] = map
    }

    private static func writeIOSWhole(_ sub: String, value: Any?, into result: inout [String: Any]) {
        if result["ios"] is [String: Any], result["ios." + sub] == nil {
            var nested = result["ios"] as? [String: Any] ?? [:]
            if let value { nested[sub] = value } else { nested.removeValue(forKey: sub) }
            result["ios"] = nested
            return
        }
        if let value {
            result["ios." + sub] = value
        } else {
            result.removeValue(forKey: "ios." + sub)
        }
    }

    // MARK: - 键与排序

    static func isSpecialTopLevel(_ key: String) -> Bool {
        if key.hasPrefix("ios.") { return true }
        switch key {
        case "计划", "任务状态", "任务计时", "完成记录", "错题本", "已删除错题", "长期任务", "ios":
            return true
        default:
            return false
        }
    }

    /// 服务端只按第一个 `/` 拆前缀，后续任务名里的斜杠原样保留；客户端不做转义。
    static func encodeComponent(_ text: String) -> String {
        text
    }

    static func decodeComponent(_ text: String) -> String {
        text
    }

    static func taskKey(_ task: [String: Any]) -> String {
        let date = task["日期"] as? String ?? ""
        let slot = task["时段"] as? String ?? ""
        let name = task["名称"] as? String ?? ""
        return "\(date)|\(slot)|\(name)"
    }

    static func recordID(_ record: [String: Any]) -> String {
        if let id = record["id"] as? String, !id.isEmpty { return id }
        let signature = [
            "rec",
            record["task"] as? String ?? "",
            record["date"] as? String ?? "",
            record["slot"] as? String ?? "",
            record["type"] as? String ?? "",
            record["completedAt"] as? String ?? ""
        ].joined(separator: "|")
        return sha1Short(signature)
    }

    static func mistakeID(_ mistake: [String: Any]) -> String {
        if let id = mistake["id"] as? String, !id.isEmpty { return id }
        let signature = [
            "mis",
            mistake["date"] as? String ?? "",
            mistake["subject"] as? String ?? "",
            mistake["point"] as? String ?? "",
            mistake["reason"] as? String ?? "",
            mistake["status"] as? String ?? ""
        ].joined(separator: "|")
        return sha1Short(signature)
    }

    static func itemID(_ item: [String: Any]) -> String {
        if let id = item["id"] as? String, !id.isEmpty { return id }
        let signature = [
            "lng",
            item["name"] as? String ?? "",
            item["title"] as? String ?? "",
            item["createdAt"] as? String ?? ""
        ].joined(separator: "|")
        return sha1Short(signature)
    }

    static func sha1Short(_ text: String, length: Int = 16) -> String {
        let digest = Insecure.SHA1.hash(data: Data(text.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(length))
    }

    private static func taskSort(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        let left = (lhs["日期"] as? String ?? "", lhs["时段"] as? String ?? "", lhs["名称"] as? String ?? "")
        let right = (rhs["日期"] as? String ?? "", rhs["时段"] as? String ?? "", rhs["名称"] as? String ?? "")
        if left.0 != right.0 { return left.0 < right.0 }
        if left.1 != right.1 { return left.1 < right.1 }
        return left.2 < right.2
    }

    private static func recordSort(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        let left = lhs["completedAt"] as? String ?? ""
        let right = rhs["completedAt"] as? String ?? ""
        if left != right { return left < right }
        return (lhs["task"] as? String ?? "") < (rhs["task"] as? String ?? "")
    }

    private static func mistakeSort(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        let left = mistakeDate(lhs)
        let right = mistakeDate(rhs)
        if left != right { return left < right }
        return mistakeID(lhs) < mistakeID(rhs)
    }

    private static func mistakeDate(_ item: [String: Any]) -> String {
        if let date = item["date"] as? String { return date }
        if let date = item["firstWrongAt"] as? String { return date }
        return item["lastWrongAt"] as? String ?? ""
    }

    private static func itemSort(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        itemID(lhs) < itemID(rhs)
    }
}