import Foundation

// MARK: - 内容热更新模型
//
// 契约见 d:\xz\work\2026-11-22\ios-app\outputs\10-内容热更新通道-设计与接口契约.md
// 兼容规则：缺字段给默认值、不认识的字段一律忽略；只处理 schemaVersion <= 1 的数据集。

struct ContentFetch {
    let notModified: Bool
    let data: Data
    let etag: String?
}

struct ContentManifest: Decodable {
    struct DatasetInfo: Decodable {
        let id: String
        let kind: String?
        let group: String?
        let title: String?
        let schemaVersion: Int?
        let version: String?
        let count: Int?
        let bytes: Int?

        enum CodingKeys: String, CodingKey {
            case id, kind, group, title, schemaVersion, version, count, bytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
            kind = try? c.decodeIfPresent(String.self, forKey: .kind)
            group = try? c.decodeIfPresent(String.self, forKey: .group)
            title = try? c.decodeIfPresent(String.self, forKey: .title)
            schemaVersion = try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)
            version = try? c.decodeIfPresent(String.self, forKey: .version)
            count = try? c.decodeIfPresent(Int.self, forKey: .count)
            bytes = try? c.decodeIfPresent(Int.self, forKey: .bytes)
        }
    }

    let schemaVersion: Int?
    let generatedAt: String?
    let datasets: [DatasetInfo]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, generatedAt, datasets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)
        generatedAt = try? c.decodeIfPresent(String.self, forKey: .generatedAt)
        datasets = (try? c.decodeIfPresent([DatasetInfo].self, forKey: .datasets)) ?? []
    }

    init(datasets: [DatasetInfo]) {
        self.schemaVersion = 1
        self.generatedAt = nil
        self.datasets = datasets
    }
}

// MARK: - 词库数据集

struct VocabDataset: Decodable {
    struct Item: Decodable {
        let group: String?
        let word: String
        let phonetic: String?
        let pos: String?
        let cn: String?
        let examples: [String]?

        enum CodingKeys: String, CodingKey {
            case group, word, phonetic, pos, cn, examples
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            group = try? c.decodeIfPresent(String.self, forKey: .group)
            word = (try? c.decodeIfPresent(String.self, forKey: .word)) ?? ""
            phonetic = try? c.decodeIfPresent(String.self, forKey: .phonetic)
            pos = try? c.decodeIfPresent(String.self, forKey: .pos)
            cn = try? c.decodeIfPresent(String.self, forKey: .cn)
            examples = (try? c.decodeIfPresent([String].self, forKey: .examples)) ?? []
        }
    }

    let schemaVersion: Int?
    let version: String?
    let items: [Item]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, version, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? []
    }
}

// MARK: - 每日名句数据集
//
// kind = "quote"。items 每条至少给 text；id 缺失时按正文前 24 字生成稳定标识。
// 未知字段忽略，schemaVersion > 1 的数据集由同步层跳过。

struct QuoteDataset: Decodable {
    struct Item: Decodable {
        let id: String?
        let text: String
        let source: String?
        let author: String?
        let detail: String?

        enum CodingKeys: String, CodingKey {
            case id, text, source, author, detail
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try? c.decodeIfPresent(String.self, forKey: .id)
            text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
            source = try? c.decodeIfPresent(String.self, forKey: .source)
            author = try? c.decodeIfPresent(String.self, forKey: .author)
            detail = try? c.decodeIfPresent(String.self, forKey: .detail)
        }
    }

    let schemaVersion: Int?
    let version: String?
    let items: [Item]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, version, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? []
    }
}
