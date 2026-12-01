import Foundation
import CryptoKit

/// 同步层专用的任意 JSON 表示。
///
/// 主存档仍然是 `[String: Any]`（写回时不能丢未知字段）；
/// 只有进出 `/api/sync/*` 的实体数据用这个类型，保证 Codable 不依赖 `Any`。
indirect enum SyncJSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([SyncJSONValue])
    case object([String: SyncJSONValue])

    // MARK: - Codable

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
            return
        }
        if let value = try? container.decode(Double.self) {
            self = .number(value)
            return
        }
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        if let value = try? container.decode([SyncJSONValue].self) {
            self = .array(value)
            return
        }
        if let value = try? container.decode([String: SyncJSONValue].self) {
            self = .object(value)
            return
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "不支持的 JSON 值")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    // MARK: - Any 互转

    /// `JSONSerialization` 产出的 NSNumber / NSNull / 数组 / 字典统一转过来。
    static func from(_ any: Any) -> SyncJSONValue {
        if any is NSNull { return .null }
        if let value = any as? SyncJSONValue { return value }
        if let value = any as? String { return .string(value) }
        // NSNumber 既可能是数字也可能是布尔，必须按 CF 类型区分。
        if let number = any as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        }
        if let value = any as? Bool { return .bool(value) }
        if let value = any as? Int { return .number(Double(value)) }
        if let value = any as? Double { return .number(value) }
        if let value = any as? [Any] { return .array(value.map(SyncJSONValue.from)) }
        if let value = any as? [String: Any] {
            return .object(value.mapValues(SyncJSONValue.from))
        }
        return .string(String(describing: any))
    }

    /// 回填主存档时用；整数保持整数，避免 elapsedMs 之类被写成 1.0。
    var anyValue: Any {
        switch self {
        case .null:
            return NSNull()
        case .bool(let value):
            return value
        case .number(let value):
            if let int = Int(exactly: value) { return int }
            return value
        case .string(let value):
            return value
        case .array(let value):
            return value.map { $0.anyValue }
        case .object(let value):
            return value.mapValues { $0.anyValue }
        }
    }

    // MARK: - 判等与展示

    /// 规范化字符串：键排序、无空白。相同语义的 JSON 一定得到同一串。
    var canonicalString: String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .number(let value):
            return Self.numberText(value)
        case .string(let value):
            return Self.quote(value)
        case .array(let value):
            return "[" + value.map { $0.canonicalString }.joined(separator: ",") + "]"
        case .object(let value):
            let keys = value.keys.sorted()
            let body = keys.map { key in
                Self.quote(key) + ":" + (value[key]?.canonicalString ?? "null")
            }
            return "{" + body.joined(separator: ",") + "}"
        }
    }

    /// 稳定哈希：同一份数据在任何设备上都得到同一个值，用于基线比对。
    var stableHash: String {
        let digest = SHA256.hash(data: Data(canonicalString.utf8))
        return "sha256:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func hash(of any: Any) -> String {
        from(any).stableHash
    }

    var objectValue: [String: SyncJSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// 冲突中心用的一句话摘要。
    var shortDescription: String {
        let text = canonicalString
        return text.count > 160 ? String(text.prefix(160)) + "…" : text
    }

    private static func numberText(_ value: Double) -> String {
        guard !value.isNaN, !value.isInfinite else { return "null" }
        if let int = Int64(exactly: value) { return String(int) }
        return String(value)
    }

    private static func quote(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let wrapped = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        // `["x"]` -> `"x"`
        return String(wrapped.dropFirst().dropLast())
    }
}