import SwiftUI
import AVKit
import WebKit
import SafariServices

// MARK: - 原生快讯图文视频块模型（还原 HLTV / 各站原版排版）

enum ArticleBlock: Identifiable {
    case lead(id: String, text: String)       // 导语加粗（如 HLTV p.headertext）
    case heading(id: String, text: String)
    case paragraph(id: String, text: String)
    case quote(id: String, text: String)
    case image(id: String, url: URL, caption: String?)
    case video(id: String, url: URL, isDirectMedia: Bool)

    var id: String {
        switch self {
        case .lead(let id, _),
             .heading(let id, _),
             .paragraph(let id, _),
             .quote(let id, _),
             .image(let id, _, _),
             .video(let id, _, _):
            return id
        }
    }

    var translatableText: String? {
        switch self {
        case .lead(_, let t), .heading(_, let t), .paragraph(_, let t), .quote(_, let t):
            return t
        case .image(_, _, let cap):
            return cap
        case .video:
            return nil
        }
    }
}

struct ParsedArticleContent {
    let blocks: [ArticleBlock]
    let leadImage: URL?
    let hasFullBody: Bool
}

// MARK: - 三级容错免配置全文翻译器（国内免墙 MyMemory 优先 → Google 备用 → Lingva 兜底）

enum ArticleTranslator {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 18
        return URLSession(configuration: cfg)
    }()

    static func translate(_ text: String) async -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return text }
        // 若本身已以中文为主，直接返回原文
        let cjkCount = clean.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        if cjkCount > clean.count / 3 { return text }

        // 1. 优先 MyMemory（实测国内/海外均直连 HTTP 200，按 450 字分片保完整）
        if let mm = await translateViaMyMemory(clean), !mm.isEmpty, mm != clean {
            return mm
        }
        // 2. 备用 Google Translate 公开接口
        if let gg = await translateViaGoogle(clean), !gg.isEmpty, gg != clean {
            return gg
        }
        // 3. 兜底 Lingva 镜像
        if let lv = await translateViaLingva(clean), !lv.isEmpty, lv != clean {
            return lv
        }
        return text
    }

    private static func translateViaMyMemory(_ text: String) async -> String? {
        let chunks = splitIntoChunks(text, maxLen: 440)
        var results: [String] = []
        for chunk in chunks {
            var comps = URLComponents(string: "https://api.mymemory.translated.net/get")!
            comps.queryItems = [
                URLQueryItem(name: "q", value: chunk),
                URLQueryItem(name: "langpair", value: "en|zh-CN")
            ]
            guard let url = comps.url else { return nil }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rd = root["responseData"] as? [String: Any],
                      let translated = rd["translatedText"] as? String,
                      !translated.isEmpty,
                      !translated.uppercased().contains("MYMEMORY WARNING") else { return nil }
                results.append(decodeBasicEntities(translated))
            } catch {
                return nil
            }
        }
        return results.joined()
    }

    private static func translateViaGoogle(_ text: String) async -> String? {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: "zh-CN"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: String(text.prefix(1800)))
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = root.first as? [Any] else { return nil }
            let merged = sentences.compactMap { ($0 as? [Any])?.first as? String }.joined()
            return merged.isEmpty ? nil : merged
        } catch {
            return nil
        }
    }

    private static func translateViaLingva(_ text: String) async -> String? {
        guard let encoded = String(text.prefix(600)).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://lingva.ml/api/v1/auto/zh/\(encoded)") else { return nil }
        do {
            let (data, resp) = try await session.data(for: URLRequest(url: url))
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let translated = root["translation"] as? String, !translated.isEmpty else { return nil }
            return translated
        } catch {
            return nil
        }
    }

    private static func splitIntoChunks(_ text: String, maxLen: Int) -> [String] {
        if text.count <= maxLen { return [text] }
        var out: [String] = []
        var cur = ""
        for sentence in text.components(separatedBy: ". ") {
            let seg = sentence.hasSuffix(".") ? sentence : (sentence + ". ")
            if cur.count + seg.count > maxLen && !cur.isEmpty {
                out.append(cur)
                cur = seg
            } else {
                cur += seg
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func decodeBasicEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

// MARK: - 精准正文 / 去广告图 / 视频提取器

enum NewsArticleExtractor {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    // 严格拦截广告、赞助商、国旗、队标、头像、分享图标等不相干图片
    private static let blockedImgKeywords = [
        "sponsor", "advert", "ads/", "/ad/", "banner", "betting", "ggbet", "1xbet", "skin",
        "casino", "promo", "partner", "affiliate", "doubleclick", "googlesyndication",
        "flag", "country", "avatar", "gravatar", "author", "logo", "icon", "badge",
        "emoji", "smiley", "spacer.gif", "pixel", "tracking", "share", "social",
        "teamlogo", "/team/", "/player/", "bodyshot", "hltv-logo", "static/img/static"
    ]

    static func parseFragment(_ html: String, baseURL: URL, isHLTV: Bool = false) -> ParsedArticleContent {
        var blocks: [ArticleBlock] = []
        var seenText = Set<String>()
        var seenMedia = Set<String>()
        var leadImage: URL?

        let cleaned = stripNoise(html)
        // 按原文顺序匹配：HLTV image-con（图+图注）、headertext 导语、标题、段落、引用、img、video、iframe
        let pattern = #"(?is)<div\b[^>]*class="[^"]*image-con[^"]*"[^>]*>([\s\S]*?)</div>(?:\s*<div\b[^>]*class="[^"]*image-desc[^"]*"[^>]*>([\s\S]*?)</div>)?|<p\b[^>]*class="[^"]*headertext[^"]*"[^>]*>([\s\S]*?)</p>|<(h[2-4]|p|blockquote)\b[^>]*>([\s\S]*?)</\4>|<img\b([^>]+)>|<video\b([^>]*)>([\s\S]*?)</video>|<iframe\b([^>]+)>[\s\S]*?</iframe>"#

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            let plain = decodeEntities(stripTags(cleaned))
            if !plain.isEmpty { blocks.append(.paragraph(id: "p-0", text: plain)) }
            return ParsedArticleContent(blocks: blocks, leadImage: nil, hasFullBody: plain.count > 120)
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var idx = 0

        for m in matches {
            // 1. HLTV 原版图文块 (<div class="image-con"> + 可选 <div class="image-desc">)
            if m.range(at: 1).location != NSNotFound {
                let imgBox = ns.substring(with: m.range(at: 1))
                let descRaw = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : nil
                let caption = descRaw.map { normalizeWhitespace(decodeEntities(stripTags($0))) }
                if let url = extractBestImage(from: imgBox, baseURL: baseURL, strictHLTV: isHLTV),
                   seenMedia.insert(canonicalMediaKey(url)).inserted {
                    if leadImage == nil { leadImage = url }
                    idx += 1
                    blocks.append(.image(id: "img-\(idx)", url: url, caption: caption?.isEmpty == false ? caption : nil))
                }
            }
            // 2. HLTV 导语加粗 (<p class="headertext">)
            else if m.range(at: 3).location != NSNotFound {
                let text = normalizeWhitespace(decodeEntities(stripTags(ns.substring(with: m.range(at: 3)))))
                if text.count >= 4, seenText.insert(text).inserted {
                    idx += 1
                    blocks.append(.lead(id: "lead-\(idx)", text: text))
                }
            }
            // 3. 标准段落 / 小标题 / 引用
            else if m.range(at: 4).location != NSNotFound {
                let tag = ns.substring(with: m.range(at: 4)).lowercased()
                let inner = ns.substring(with: m.range(at: 5))

                for imgURL in extractImages(from: inner, baseURL: baseURL, strictHLTV: isHLTV) {
                    if seenMedia.insert(canonicalMediaKey(imgURL)).inserted {
                        if leadImage == nil { leadImage = imgURL }
                        idx += 1
                        blocks.append(.image(id: "img-\(idx)", url: imgURL, caption: nil))
                    }
                }
                for (vidURL, direct) in extractVideos(from: inner, baseURL: baseURL) {
                    if seenMedia.insert(vidURL.absoluteString).inserted {
                        idx += 1
                        blocks.append(.video(id: "vid-\(idx)", url: vidURL, isDirectMedia: direct))
                    }
                }

                let text = normalizeWhitespace(decodeEntities(stripTags(inner)))
                guard text.count >= 3, !isNoiseParagraph(text), seenText.insert(text).inserted else { continue }
                idx += 1
                if tag.hasPrefix("h") {
                    blocks.append(.heading(id: "h-\(idx)", text: text))
                } else if tag == "blockquote" {
                    blocks.append(.quote(id: "q-\(idx)", text: text))
                } else {
                    blocks.append(.paragraph(id: "p-\(idx)", text: text))
                }
            }
            // 4. 独立 <img>
            else if m.range(at: 6).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 6))
                if let url = extractImgURL(attrs: attrs, baseURL: baseURL, strictHLTV: isHLTV),
                   seenMedia.insert(canonicalMediaKey(url)).inserted {
                    if leadImage == nil { leadImage = url }
                    let alt = extractAttr("alt", from: attrs)
                    idx += 1
                    blocks.append(.image(id: "img-\(idx)", url: url, caption: alt?.isEmpty == false ? alt : nil))
                }
            }
            // 5. 独立 <video>
            else if m.range(at: 7).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 7))
                let inner = m.range(at: 8).location != NSNotFound ? ns.substring(with: m.range(at: 8)) : ""
                let rawSrc = extractAttr("src", from: attrs) ?? extractAttr("src", from: inner)
                if let rawSrc, let u = resolveURL(rawSrc, baseURL: baseURL),
                   seenMedia.insert(u.absoluteString).inserted {
                    idx += 1
                    blocks.append(.video(id: "vid-\(idx)", url: u, isDirectMedia: true))
                }
            }
            // 6. 独立 <iframe> 视频
            else if m.range(at: 9).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 9))
                if let rawSrc = extractAttr("src", from: attrs) ?? extractAttr("data-src", from: attrs),
                   let u = resolveURL(rawSrc, baseURL: baseURL),
                   isVideoEmbed(u),
                   seenMedia.insert(u.absoluteString).inserted {
                    idx += 1
                    blocks.append(.video(id: "vid-\(idx)", url: u, isDirectMedia: false))
                }
            }
        }

        let charCount = blocks.reduce(0) { acc, b in acc + (b.translatableText?.count ?? 0) }
        return ParsedArticleContent(blocks: blocks, leadImage: leadImage, hasFullBody: charCount >= 160)
    }

    static func fetchFullArticle(url: URL, fallbackHTML: String?) async -> ParsedArticleContent {
        let isHLTV = (url.host ?? "").lowercased().contains("hltv.org")
        let initial = fallbackHTML.map { parseFragment($0, baseURL: url, isHLTV: isHLTV) }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  data.count <= 3_500_000 else {
                return initial ?? ParsedArticleContent(blocks: [], leadImage: nil, hasFullBody: false)
            }
            let html = decodeHTML(data)
            let mainRegion = isHLTV ? extractHLTVArticleBody(from: html) : extractMainContainer(from: html)
            let parsed = parseFragment(mainRegion, baseURL: url, isHLTV: isHLTV)

            if !parsed.blocks.isEmpty {
                return parsed
            }
            return initial ?? ParsedArticleContent(blocks: [], leadImage: nil, hasFullBody: false)
        } catch {
            return initial ?? ParsedArticleContent(blocks: [], leadImage: nil, hasFullBody: false)
        }
    }

    // MARK: - HLTV 专属纯净正文提取（彻底隔绝广告、侧栏、评论区与战队图标）

    private static func extractHLTVArticleBody(from html: String) -> String {
        guard let startRange = html.range(of: #"class="[^"]*newsdsl[^"]*""#, options: .regularExpression) else {
            return extractMainContainer(from: html)
        }
        let tail = String(html[startRange.lowerBound...])
        // 在评论区 / 相关新闻 / 底部作者卡处精准截断
        let stopMarkers = [
            "class=\"news-forum",
            "class=\"forum-bottom",
            "id=\"news-comments",
            "class=\"related-news",
            "class=\"news-author",
            "class=\"news-footer",
            "class=\"social-media-buttons"
        ]
        var cut = tail.endIndex
        for marker in stopMarkers {
            if let r = tail.range(of: marker), r.lowerBound < cut {
                cut = r.lowerBound
            }
        }
        var body = String(tail[..<cut])
        // 剔除 HLTV 文中可能穿插的广告位与赛事小组件
        let hltvJunkPatterns = [
            #"(?is)<div\b[^>]*class="[^"]*(?:ad-|advert|sponsor|betting|widget|match-box|promo|banner)[^"]*"[^>]*>[\s\S]*?</div>"#,
            #"(?is)<a\b[^>]*class="[^"]*(?:sponsor|bet|promo)[^"]*"[^>]*>[\s\S]*?</a>"#
        ]
        for p in hltvJunkPatterns {
            body = body.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        return body
    }

    private static func extractMainContainer(from html: String) -> String {
        let patterns = [
            #"(?is)<div\b[^>]*(?:id|class)="[^"]*(?:post_content|paragraph|news-content|article-content|article_content|left_zw|newstext|entry-content|detail-content)[^"]*"[^>]*>([\s\S]*?)</div>\s*(?:<div\b[^>]*(?:comment|footer|related|share|ad)|</section>|</main>)"#,
            #"(?is)<article\b[^>]*>([\s\S]*?)</article>"#,
            #"(?is)<main\b[^>]*>([\s\S]*?)</main>"#
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
               m.range(at: 1).location != NSNotFound {
                let candidate = (html as NSString).substring(with: m.range(at: 1))
                if candidate.count > 240 { return candidate }
            }
        }
        return html
    }

    private static func stripNoise(_ html: String) -> String {
        var s = html
        for tag in ["script", "style", "noscript", "svg", "nav", "footer", "aside", "form", "header"] {
            s = s.replacingOccurrences(of: #"(?is)<\#(tag)\b[^>]*>[\s\S]*?</\#(tag)>"#, with: "", options: .regularExpression)
        }
        return s
    }

    private static func extractBestImage(from box: String, baseURL: URL, strictHLTV: Bool) -> URL? {
        if let re = try? NSRegularExpression(pattern: #"(?is)<img\b([^>]+)>"#),
           let m = re.firstMatch(in: box, range: NSRange(location: 0, length: (box as NSString).length)) {
            let attrs = (box as NSString).substring(with: m.range(at: 1))
            if let u = extractImgURL(attrs: attrs, baseURL: baseURL, strictHLTV: strictHLTV) { return u }
        }
        // 兼容 <picture><source srcset="https://... 1x, ...">
        if let re = try? NSRegularExpression(pattern: #"(?is)srcset=["']([^"']+)["']"#),
           let m = re.firstMatch(in: box, range: NSRange(location: 0, length: (box as NSString).length)) {
            let raw = (box as NSString).substring(with: m.range(at: 1))
            let first = raw.split(separator: ",").first?.split(separator: " ").first.map(String.init) ?? ""
            if let u = resolveURL(first, baseURL: baseURL), !isBlockedImage(url: u, attrs: "", strictHLTV: strictHLTV) {
                return u
            }
        }
        return nil
    }

    private static func extractImages(from html: String, baseURL: URL, strictHLTV: Bool) -> [URL] {
        guard let re = try? NSRegularExpression(pattern: #"(?is)<img\b([^>]+)>"#) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            extractImgURL(attrs: ns.substring(with: m.range(at: 1)), baseURL: baseURL, strictHLTV: strictHLTV)
        }
    }

    private static func extractImgURL(attrs: String, baseURL: URL, strictHLTV: Bool) -> URL? {
        // 过滤明显的小图标（声明 width/height < 120）
        if let wStr = extractAttr("width", from: attrs), let w = Int(wStr.filter(\.isNumber)), w > 0 && w < 120 { return nil }
        if let hStr = extractAttr("height", from: attrs), let h = Int(hStr.filter(\.isNumber)), h > 0 && h < 80 { return nil }

        let raw = extractAttr("data-original", from: attrs)
            ?? extractAttr("data-src", from: attrs)
            ?? extractAttr("data-lazy-src", from: attrs)
            ?? extractAttr("src", from: attrs)
        guard let raw, !raw.hasPrefix("data:"), let u = resolveURL(raw, baseURL: baseURL) else { return nil }
        guard !isBlockedImage(url: u, attrs: attrs, strictHLTV: strictHLTV) else { return nil }
        return u
    }

    private static func isBlockedImage(url: URL, attrs: String, strictHLTV: Bool) -> Bool {
        let lowURL = url.absoluteString.lowercased()
        let lowAttrs = attrs.lowercased()
        if strictHLTV {
            // HLTV 正文图片几乎全部来自 img-cdn.hltv.org/gallerypicture 或 img-cdn.hltv.org/image
            let host = (url.host ?? "").lowercased()
            if host.contains("hltv.org") && !lowURL.contains("gallerypicture") && !lowURL.contains("/image/") && !lowURL.contains("img-cdn") {
                return true
            }
        }
        for kw in blockedImgKeywords {
            if lowURL.contains(kw) || lowAttrs.contains(kw) { return true }
        }
        return false
    }

    private static func canonicalMediaKey(_ url: URL) -> String {
        (url.host ?? "") + url.path
    }

    private static func isNoiseParagraph(_ text: String) -> Bool {
        let low = text.lowercased()
        return low == "advertisement" || low == "sponsored" || low.hasPrefix("read more:") || low.count < 3
    }

    private static func extractVideos(from html: String, baseURL: URL) -> [(URL, Bool)] {
        var res: [(URL, Bool)] = []
        if let re = try? NSRegularExpression(pattern: #"(?is)<(?:video|source)\b([^>]+)>"#) {
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: m.range(at: 1))
                if let src = extractAttr("src", from: attrs), let u = resolveURL(src, baseURL: baseURL) {
                    res.append((u, true))
                }
            }
        }
        if let re = try? NSRegularExpression(pattern: #"(?is)<iframe\b([^>]+)>"#) {
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: m.range(at: 1))
                if let src = extractAttr("src", from: attrs) ?? extractAttr("data-src", from: attrs),
                   let u = resolveURL(src, baseURL: baseURL), isVideoEmbed(u) {
                    res.append((u, false))
                }
            }
        }
        return res
    }

    private static func decodeHTML(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gb)) ?? String(decoding: data, as: UTF8.self)
    }

    private static func extractAttr(_ name: String, from attrs: String) -> String? {
        let p = #"(?is)\b\#(name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let re = try? NSRegularExpression(pattern: p),
              let m = re.firstMatch(in: attrs, range: NSRange(location: 0, length: (attrs as NSString).length)) else { return nil }
        let ns = attrs as NSString
        for i in 1...3 where m.range(at: i).location != NSNotFound {
            let v = ns.substring(with: m.range(at: i)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { return decodeEntities(v) }
        }
        return nil
    }

    private static func resolveURL(_ raw: String, baseURL: URL) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("//") { s = "https:" + s }
        guard let u = URL(string: s, relativeTo: baseURL)?.absoluteURL else { return nil }
        if u.scheme == "http" {
            var comps = URLComponents(url: u, resolvingAgainstBaseURL: false)
            comps?.scheme = "https"
            return comps?.url
        }
        return u.scheme == "https" ? u : nil
    }

    private static func isVideoEmbed(_ url: URL) -> Bool {
        let h = (url.host ?? "").lowercased()
        let p = url.absoluteString.lowercased()
        return h.contains("bilibili.com") || h.contains("youtube.com") || h.contains("youtu.be")
            || h.contains("vimeo.com") || h.contains("twitch.tv") || p.contains("player") || p.contains("video")
    }

    private static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"(?is)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#8217;", with: "’")
            .replacingOccurrences(of: "&#8220;", with: "“")
            .replacingOccurrences(of: "&#8221;", with: "”")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

// MARK: - 轻量视频播放器

private struct EmbeddedVideoFrame: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.load(URLRequest(url: url))
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct DirectVideoBox: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player).frame(height: 220)
            } else {
                ZStack {
                    DS.Palette.card3
                    Button {
                        player = AVPlayer(url: url)
                        player?.play()
                    } label: {
                        Label("播放正文视频", systemImage: "play.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.control)
                            .background(DS.Palette.card)
                    }
                }
                .frame(height: 200)
            }
        }
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        .onDisappear { player?.pause() }
    }
}

private struct SafariFallbackSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

// MARK: - 原生快讯阅读页（原版排版 + 去广告 + 一键翻译全文）

struct NewsArticleReaderView: View {
    let article: NewsArticle
    var onOpenBiliURL: ((URL) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var content: ParsedArticleContent?
    @State private var loading = true
    @State private var fontScale: CGFloat = 1.0
    @State private var previewImageURL: URL?
    @State private var showOriginalWeb = false

    // 全文翻译状态
    @State private var showTranslated = false
    @State private var translating = false
    @State private var translatedTitle: String?
    @State private var translatedMap: [String: String] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                    // 来源、时间与一键翻译按钮
                    HStack(spacing: DS.Spacing.sm) {
                        Text(article.source.publisher)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xxs)
                            .background(DS.Palette.brass.opacity(0.14))
                        Text(article.published.formatted(.dateTime.month().day().hour().minute()))
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        Button {
                            Task { await toggleTranslation() }
                        } label: {
                            HStack(spacing: DS.Spacing.xs) {
                                if translating {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "character.book.closed")
                                        .font(.caption)
                                }
                                Text(translating ? "翻译中…" : (showTranslated ? "查看原文" : "翻译全文"))
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.xs)
                            .background(showTranslated ? DS.Palette.accent.opacity(0.16) : DS.Palette.cold.opacity(0.16))
                            .foregroundStyle(showTranslated ? DS.Palette.accentBright : DS.Palette.cold)
                            .overlay(Rectangle().stroke(showTranslated ? DS.Palette.accent : DS.Palette.cold.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(translating)
                    }

                    // 原版标题（翻译后显示中文）
                    Text(showTranslated ? (translatedTitle ?? article.title) : article.title)
                        .font(.system(size: 21 * fontScale, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    // 原版图文视频流
                    if let blocks = content?.blocks, !blocks.isEmpty {
                        ForEach(blocks) { block in
                            blockView(block)
                        }
                    } else if loading {
                        VStack(spacing: DS.Spacing.control) {
                            ProgressView("正在纯净提取原文排版与媒体…")
                                .font(.subheadline)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        Text("该站点暂未开放静态正文提取，可点下方查看原网页。")
                            .font(.subheadline)
                            .foregroundStyle(DS.Palette.text2)
                            .padding(DS.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    }

                    Divider().padding(.top, DS.Spacing.sm)

                    HStack(spacing: DS.Spacing.md) {
                        Button { showOriginalWeb = true } label: {
                            Label("查看原网页", systemImage: "safari")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                        }.buttonStyle(.plain)

                        Button { Task { await loadArticle() } } label: {
                            Label("重新提取", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DS.Palette.brass)
                                .padding(.horizontal, DS.Layout.gutter).frame(minHeight: 42)
                                .background(DS.Palette.card)
                                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                    .padding(.bottom, 26)
                }
                .padding(.horizontal, DS.Spacing.airy)
                .padding(.top, DS.Spacing.md)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle(article.source.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("标准字号") { fontScale = 1.0 }
                        Button("较大字号") { fontScale = 1.12 }
                        Button("护眼大字") { fontScale = 1.24 }
                    } label: { Image(systemName: "textformat.size") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .studyToneColorScheme()
        .task(id: article.id) { await loadArticle() }
        .sheet(isPresented: $showOriginalWeb) { SafariFallbackSheet(url: article.url).ignoresSafeArea() }
        .fullScreenCover(item: Binding(
            get: { previewImageURL.map { IdentifiableURL(url: $0) } },
            set: { previewImageURL = $0?.url }
        )) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                AsyncImage(url: item.url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                Button { previewImageURL = nil } label: {
                    Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white).padding(DS.Spacing.lg)
                }
            }
        }
    }

    private func loadArticle() async {
        loading = true
        let isHLTV = (article.url.host ?? "").lowercased().contains("hltv.org")
        if let raw = article.summaryHTML, !raw.isEmpty {
            let quick = NewsArticleExtractor.parseFragment(raw, baseURL: article.url, isHLTV: isHLTV)
            if !quick.blocks.isEmpty { content = quick }
        }
        content = await NewsArticleExtractor.fetchFullArticle(url: article.url, fallbackHTML: article.summaryHTML)
        loading = false
    }

    private func toggleTranslation() async {
        if showTranslated {
            showTranslated = false
            return
        }
        if translatedTitle != nil && !translatedMap.isEmpty {
            showTranslated = true
            return
        }
        translating = true
        defer { translating = false }

        let blocks = content?.blocks ?? []
        let titleRes = await ArticleTranslator.translate(article.title)
        translatedTitle = titleRes

        var map: [String: String] = [:]
        await withTaskGroup(of: (String, String).self) { group in
            for b in blocks {
                guard let txt = b.translatableText, !txt.isEmpty else { continue }
                let bid = b.id
                group.addTask {
                    (bid, await ArticleTranslator.translate(txt))
                }
            }
            for await (bid, translated) in group {
                map[bid] = translated
            }
        }
        translatedMap = map
        showTranslated = true
    }

    private func displayText(for id: String, original: String) -> String {
        showTranslated ? (translatedMap[id] ?? original) : original
    }

    @ViewBuilder
    private func blockView(_ block: ArticleBlock) -> some View {
        switch block {
        case .lead(let id, let text):
            Text(displayText(for: id, original: text))
                .font(.system(size: 16.5 * fontScale, weight: .semibold))
                .foregroundStyle(DS.Palette.text1)
                .lineSpacing(6)
                .padding(.vertical, DS.Spacing.xs)

        case .heading(let id, let text):
            HStack(spacing: DS.Spacing.sm) {
                Rectangle().fill(DS.Palette.accent).frame(width: 3, height: 16)
                Text(displayText(for: id, original: text))
                    .font(.system(size: 17 * fontScale, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
            }
            .padding(.top, DS.Spacing.sm)

        case .paragraph(let id, let text):
            Text(displayText(for: id, original: text))
                .font(.system(size: 15.5 * fontScale))
                .foregroundStyle(DS.Palette.text1)
                .lineSpacing(7)
                .textSelection(.enabled)

        case .quote(let id, let text):
            Text(displayText(for: id, original: text))
                .font(.system(size: 14.5 * fontScale))
                .foregroundStyle(DS.Palette.text2)
                .lineSpacing(5.5)
                .padding(DS.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.card)
                .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 3) }

        case .image(let id, let url, let caption):
            VStack(alignment: .center, spacing: DS.Spacing.tight) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().frame(maxWidth: .infinity)
                            .onTapGesture { previewImageURL = url }
                    case .failure:
                        EmptyView()
                    default:
                        ZStack { DS.Palette.card3; ProgressView().controlSize(.small) }.frame(height: 170)
                    }
                }
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                if let caption, !caption.isEmpty {
                    Text(displayText(for: id, original: caption))
                        .font(.caption)
                        .foregroundStyle(DS.Palette.text3)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)

        case .video(_, let url, let direct):
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                if direct {
                    DirectVideoBox(url: url)
                } else {
                    EmbeddedVideoFrame(url: url).frame(height: 220)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                if BiliLink.allows(url), let onOpenBiliURL {
                    Button { dismiss(); onOpenBiliURL(url) } label: {
                        Label("在内置 B 站播放器打开此视频", systemImage: "play.rectangle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.brass)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
