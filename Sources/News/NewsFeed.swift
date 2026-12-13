import Foundation

enum NewsSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case hltv, world, tech, dev, diy, art, geo
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hltv: return "HLTV"
        case .world: return "要闻"
        case .tech: return "科技"
        case .dev: return "开发"
        case .diy: return "DIY"
        case .art: return "绘画"
        case .geo: return "地理"
        }
    }
    var publisher: String {
        switch self {
        case .hltv: return "HLTV"
        case .world: return "中国新闻网"
        case .tech: return "IT之家"
        case .dev: return "开源中国"
        case .diy: return "Hackaday"
        case .art: return "Colossal"
        case .geo: return "NASA Earth"
        }
    }
    var feed: URL {
        let path: String
        switch self {
        case .hltv: path = "https://www.hltv.org/rss/news"
        case .world: path = "https://www.chinanews.com.cn/rss/scroll-news.xml"
        case .tech: path = "https://www.ithome.com/rss/"
        case .dev: path = "https://www.oschina.net/news/rss"
        case .diy: path = "https://hackaday.com/blog/feed/"
        case .art: path = "https://www.thisiscolossal.com/feed/"
        case .geo: path = "https://www.nasa.gov/earth/feed/"
        }
        return URL(string: path)!
    }

    func accepts(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        if self == .geo && host == "science.nasa.gov" { return true }
        if self == .dev && host == "my.oschina.net" { return true }
        return host == feed.host
    }
}

struct NewsArticle: Identifiable, Codable, Sendable {
    let source: NewsSource
    let title: String
    let url: URL
    let published: Date
    var summaryHTML: String? = nil
    var coverURL: URL? = nil
    var id: URL { url }

    func isCurrent(at now: Date) -> Bool {
        // 以发布时间判定时效；刷新缓存不会让旧闻重新变新。
        let age = now.timeIntervalSince(published)
        return age >= -300 && age < 7 * 86400
    }

    static func ordered(_ articles: [Self], now: Date) -> [Self] {
        var seen = Set<URL>()
        return articles.sorted { $0.published > $1.published }
            .filter { $0.isCurrent(at: now) && $0.source.accepts($0.url) && seen.insert($0.url).inserted }
    }
}

enum NewsIssue: Error { case invalid, unavailable }

/// 仅解析 RSS 条目的标题、链接和时间。忽略正文、内嵌网页和媒体附件。
final class NewsXML: NSObject, XMLParserDelegate {
    private let source: NewsSource
    private var stack: [String] = []
    private var fields: [String: String] = [:]
    private var articles: [NewsArticle] = []
    private let dateFormats: [DateFormatter] = ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z"].map { fmt in
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT: 0)
        date.dateFormat = fmt
        return date
    }

    init(source: NewsSource) { self.source = source }

    func parse(_ data: Data, now: Date) throws -> [NewsArticle] {
        guard !data.isEmpty, data.count <= 1_200_000,
              data.range(of: Data("<!DOCTYPE".utf8)) == nil else { throw NewsIssue.invalid }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = self
        guard parser.parse(), !articles.isEmpty else { throw NewsIssue.invalid }
        return Array(NewsArticle.ordered(articles, now: now).prefix(30))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        if stack.count > 48 { parser.abortParsing(); return }
        stack.append(elementName)
        if elementName == "item" { fields = [:] }
        if stack.count >= 2, stack[stack.count - 2] == "item" {
            let lower = elementName.lowercased()
            if (lower == "media:content" || lower == "media:thumbnail" || lower == "enclosure"),
               let rawURL = attributeDict["url"],
               let u = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
               u.scheme?.lowercased() == "https",
               fields["cover"] == nil {
                fields["cover"] = u.absoluteString
            }
        }
    }

    private func append(_ string: String) {
        guard stack.count >= 2, stack[stack.count - 2] == "item",
              let key = stack.last else { return }
        let limit: Int
        if ["title", "link", "pubDate"].contains(key) {
            limit = 4096
        } else if ["description", "content:encoded"].contains(key) {
            limit = 65_536
        } else {
            return
        }
        guard (fields[key]?.utf8.count ?? 0) + string.utf8.count <= limit else { return }
        fields[key, default: ""] += string
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { append(string) }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        append(String(decoding: CDATABlock, as: UTF8.self))
    }
    private func publicationDate(_ timestamp: String) -> Date? {
        let stamp = timestamp.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " GMT", with: " +0000")
            .replacingOccurrences(of: " UTC", with: " +0000")
        return dateFormats.lazy.compactMap { $0.date(from: stamp) }.first
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        _ = stack.popLast()
        guard elementName == "item",
              let raw = fields["title"], let link = fields["link"], let timestamp = fields["pubDate"],
              let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), source.accepts(url),
              let date = publicationDate(timestamp)
        else { return }
        let title = raw.replacingOccurrences(of: "&#8217;", with: "’")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !title.isEmpty else { return }
        let bodyHTML = fields["content:encoded"] ?? fields["description"]
        let cover = fields["cover"].flatMap(URL.init(string:))
        articles.append(NewsArticle(source: source, title: String(title.prefix(240)), url: url, published: date,
                                    summaryHTML: bodyHTML, coverURL: cover))
    }
}

struct NewsBatch: Codable, Sendable {
    let articles: [NewsArticle]
    var checked: Date
    let etag: String?
    let modified: String?
}

private final class NewsRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum NewsClient {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 18
        return URLSession(configuration: config, delegate: NewsRedirectPolicy(), delegateQueue: nil)
    }()

    static func load(_ source: NewsSource, previous: NewsBatch?) async throws -> NewsBatch {
        var request = URLRequest(url: source.feed)
        request.setValue("StudyHelper/1.1 (RSS reader)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/rss+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        request.setValue(previous?.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(previous?.modified, forHTTPHeaderField: "If-Modified-Since")
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw NewsIssue.unavailable }
        if http.statusCode == 304, var previous {
            previous.checked = Date()
            return previous
        }
        guard http.statusCode == 200 else { throw NewsIssue.unavailable }
        let now = Date()
        let articles = try NewsXML(source: source).parse(data, now: now)
        return NewsBatch(articles: articles, checked: now, etag: http.value(forHTTPHeaderField: "ETag"),
                         modified: http.value(forHTTPHeaderField: "Last-Modified"))
    }
}
