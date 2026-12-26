import Foundation

/// 用户配置保留旧标识；官方已合并为同一模型的两种模式。
enum StudyChatOptions {
    static let quick = "deepseek-chat"
    static let reasoning = "deepseek-reasoner"
    static let pro = "deepseek-v4-pro"
    static let strengths = ["low", "high", "max"]
    static let strengthNames = ["低", "中", "高"]

    static func serviceModel(_ choice: String) -> String {
        choice == pro ? pro : "deepseek-flash"
    }

    static func effort(_ choice: String, _ raw: String?) -> String {
        guard choice != quick else { return "low" }
        guard let raw, strengths.contains(raw) else { return "high" }
        return raw
    }

    static func configureDirect(_ body: inout [String: Any], choice: String, strength: String?) {
        body["model"] = serviceModel(choice)
        let thinking = choice != quick
        body["thinking"] = ["type": thinking ? "enabled" : "disabled"]
        body["reasoning_effort"] = thinking ? effort(choice, strength) : nil
    }

    static func label(_ choice: String) -> String {
        switch choice {
        case reasoning: return "R1 推理"
        case pro: return "Pro"
        default: return "V3 快答"
        }
    }
}

/// 原文留在会话、复制和导出中。屏幕和朗读只消费各自的展示结果。
struct AnswerContent {
    enum Block: Equatable {
        case title(Int, String)
        case text(String)
        case item(String, String)
        case quote(String)
        case code(String, String)
        case rule
    }

    static func blocks(_ source: String) -> [Block] {
        var result = [Block]()
        var lines = [String]()
        var fence: String?
        var language = ""
        func flush() {
            if !lines.isEmpty { result.append(.text(lines.joined(separator: "\n"))) }
            lines.removeAll(keepingCapacity: true)
        }
        for raw in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                if line.hasPrefix(marker) {
                    result.append(.code(language, lines.joined(separator: "\n")))
                    lines.removeAll(keepingCapacity: true)
                    fence = nil
                } else { lines.append(raw) }
                continue
            }
            let marker = String(line.prefix(3))
            if marker == "```" || marker == "~~~" {
                flush()
                fence = marker
                language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if line.isEmpty {
                flush()
            } else if ["---", "***", "___"].contains(line) {
                flush()
                result.append(.rule)
            } else if line.hasPrefix(">") {
                flush()
                result.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else if let split = line.firstIndex(where: { $0.isWhitespace }) {
                let prefix = String(line[..<split])
                let value = String(line[split...]).trimmingCharacters(in: .whitespaces)
                if (1...6).contains(prefix.count), prefix.allSatisfy({ $0 == "#" }) {
                    flush()
                    result.append(.title(prefix.count, value))
                } else if ["-", "*", "+"].contains(prefix) {
                    flush()
                    result.append(.item("•", value))
                } else if (2...6).contains(prefix.count), prefix.last == "." || prefix.last == ")",
                          prefix.dropLast().allSatisfy(\.isNumber) {
                    flush()
                    result.append(.item(prefix, value))
                } else { lines.append(raw) }
            } else { lines.append(raw) }
        }
        if fence != nil { result.append(.code(language, lines.joined(separator: "\n"))) }
        else { flush() }
        return result
    }

    static func spoken(_ source: String) -> [String] {
        let plain = blocks(source).compactMap { block -> String? in
            switch block {
            case .title(_, let value), .text(let value), .quote(let value): return value
            case .item(let index, let value): return index == "•" ? value : index + " " + value
            case .code, .rule: return nil
            }
        }.joined(separator: "\n")
        var text = plain
        let substitutions = [
            (#"!?\[([^\]\n]+)\]\([^\n)]*\)"#, "$1"),
            (#"https?://[^\s，。！？；]+"#, ""),
            (#"\\frac\{([^{}]+)\}\{([^{}]+)\}"#, "$2 分之 $1"),
            (#"\\sqrt\{([^{}]+)\}"#, "根号 $1"),
            (#"\\(?:times|cdot)\b|×"#, " 乘以 "), (#"\\div\b|÷"#, " 除以 "),
            (#"\^\{?2\}?(?![0-9])|²"#, " 的平方 "), (#"\^\{?3\}?(?![0-9])|³"#, " 的立方 "),
            (#"\\leq?\b|≤|<="#, " 小于等于 "), (#"\\geq?\b|≥|>="#, " 大于等于 "),
            (#"\\neq?\b|≠|!="#, " 不等于 "), (#"="#, " 等于 "), (#"\+"#, " 加 "),
            (#"(\d+(?:\.\d+)?)%"#, "百分之$1"),
            (#"(?:\*\*|__|~~|`|\$|\\[\[\]()])"#, ""), (#"(?<=\d)\s*\*\s*(?=\d)"#, " 乘以 "),
            (#"(?<!\w)\*|\*(?!\w)"#, ""), (#"[ \t]+"#, " "), (#"\s*\n\s*"#, "。")
        ]
        for (pattern, replacement) in substitutions {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        // 分段送给系统。长回答可以及时停止，调速只需重读当前句。
        var phrases = [String]()
        var phrase = ""
        for ch in text {
            phrase.append(ch)
            if phrase.count >= 180 || "。！？!?；".contains(ch) {
                let value = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.contains(where: { $0.isLetter || $0.isNumber }) { phrases.append(value) }
                phrase = ""
            }
        }
        let tail = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if tail.contains(where: { $0.isLetter || $0.isNumber }) { phrases.append(tail) }
        return phrases
    }
}
