import SwiftUI
import AVKit
import WebKit
import SafariServices

// MARK: - 原生快讯图文视频块模型

enum ArticleBlock: Identifiable {
    case heading(id: String, text: String)
    case paragraph(id: String, text: String)
    case quote(id: String, text: String)
    case image(id: String, url: URL, caption: String?)
    case video(id: String, url: URL, isDirectMedia: Bool)

    var id: String {
        switch self {
        case .heading(let id, _),
             .paragraph(let id, _),
             .quote(let id, _),
             .image(let id, _, _),
             .video(let id, _, _):
            return id
        }
    }
}

struct ParsedArticleContent {
    let blocks: [ArticleBlock]
    let leadImage: URL?
    let hasFullBody: Bool
}

// MARK: - HTML 正文 / 图片 / 视频提取器

enum NewsArticleExtractor {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    static func parseFragment(_ html: String, baseURL: URL) -> ParsedArticleContent {
        var blocks: [ArticleBlock] = []
        var seenText = Set<String>()
        var seenMedia = Set<String>()
        var leadImage: URL?

        let cleaned = stripNoise(html)
        // 按原文顺序扫描 h2/h3/h4、p、blockquote、img、video、iframe
        let pattern = #"(?is)<(h[2-4]|p|blockquote|li)\b[^>]*>([\s\S]*?)</\1>|<img\b([^>]+)>|<video\b([^>]*)>([\s\S]*?)</video>|<iframe\b([^>]+)>[\s\S]*?</iframe>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            let plain = decodeEntities(stripTags(cleaned))
            if !plain.isEmpty {
                blocks.append(.paragraph(id: "p-0", text: plain))
            }
            return ParsedArticleContent(blocks: blocks, leadImage: nil, hasFullBody: plain.count > 120)
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var idx = 0

        for m in matches {
            // 1. 文本块（内部可能夹杂 img/video/iframe，优先提取其中媒体再提文本）
            if m.range(at: 1).location != NSNotFound {
                let tag = ns.substring(with: m.range(at: 1)).lowercased()
                let inner = ns.substring(with: m.range(at: 2))

                // 提取块内嵌图片
                for imgURL in extractImages(from: inner, baseURL: baseURL) {
                    if seenMedia.insert(imgURL.absoluteString).inserted {
                        if leadImage == nil { leadImage = imgURL }
                        idx += 1
                        blocks.append(.image(id: "img-\(idx)", url: imgURL, caption: nil))
                    }
                }
                // 提取块内嵌视频
                for (vidURL, direct) in extractVideos(from: inner, baseURL: baseURL) {
                    if seenMedia.insert(vidURL.absoluteString).inserted {
                        idx += 1
                        blocks.append(.video(id: "vid-\(idx)", url: vidURL, isDirectMedia: direct))
                    }
                }

                let text = normalizeWhitespace(decodeEntities(stripTags(inner)))
                guard text.count >= 2, seenText.insert(text).inserted else { continue }
                idx += 1
                if tag.hasPrefix("h") {
                    blocks.append(.heading(id: "h-\(idx)", text: text))
                } else if tag == "blockquote" {
                    blocks.append(.quote(id: "q-\(idx)", text: text))
                } else {
                    blocks.append(.paragraph(id: "p-\(idx)", text: text))
                }
            }
            // 2. 独立 <img>
            else if m.range(at: 3).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 3))
                if let url = extractImgURL(attrs: attrs, baseURL: baseURL),
                   seenMedia.insert(url.absoluteString).inserted {
                    if leadImage == nil { leadImage = url }
                    let alt = extractAttr("alt", from: attrs)
                    idx += 1
                    blocks.append(.image(id: "img-\(idx)", url: url, caption: alt?.isEmpty == false ? alt : nil))
                }
            }
            // 3. 独立 <video>
            else if m.range(at: 4).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 4))
                let inner = m.range(at: 5).location != NSNotFound ? ns.substring(with: m.range(at: 5)) : ""
                let rawSrc = extractAttr("src", from: attrs) ?? extractAttr("src", from: inner)
                if let rawSrc, let u = resolveURL(rawSrc, baseURL: baseURL),
                   seenMedia.insert(u.absoluteString).inserted {
                    idx += 1
                    blocks.append(.video(id: "vid-\(idx)", url: u, isDirectMedia: true))
                }
            }
            // 4. 独立 <iframe>
            else if m.range(at: 6).location != NSNotFound {
                let attrs = ns.substring(with: m.range(at: 6))
                if let rawSrc = extractAttr("src", from: attrs) ?? extractAttr("data-src", from: attrs),
                   let u = resolveURL(rawSrc, baseURL: baseURL),
                   isVideoEmbed(u),
                   seenMedia.insert(u.absoluteString).inserted {
                    idx += 1
                    blocks.append(.video(id: "vid-\(idx)", url: u, isDirectMedia: false))
                }
            }
        }

        let charCount = blocks.reduce(0) { acc, b in
            switch b {
            case .paragraph(_, let t), .quote(_, let t), .heading(_, let t): return acc + t.count
            default: return acc
            }
        }
        return ParsedArticleContent(blocks: blocks, leadImage: leadImage, hasFullBody: charCount >= 180)
    }

    /// 抓取原网页并提取完整图文视频
    static func fetchFullArticle(url: URL, fallbackHTML: String?) async -> ParsedArticleContent {
        let initial = fallbackHTML.map { parseFragment($0, baseURL: url) }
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
            let ogImg = extractMeta("og:image", from: html).flatMap { resolveURL($0, baseURL: url) }
            let ogVid = extractMeta("og:video", from: html).flatMap { resolveURL($0, baseURL: url) }
            let mainRegion = extractMainContainer(from: html)
            var parsed = parseFragment(mainRegion, baseURL: url)

            var finalBlocks = parsed.blocks
            if let ogVid, !finalBlocks.contains(where: {
                if case .video(_, let u, _) = $0 { return u == ogVid }
                return false
            }) {
                let isDirect = ogVid.pathExtension.lowercased() == "mp4" || ogVid.pathExtension.lowercased() == "m3u8"
                finalBlocks.insert(.video(id: "og-vid", url: ogVid, isDirectMedia: isDirect), at: 0)
            }

            let mergedLead = parsed.leadImage ?? ogImg ?? initial?.leadImage
            if finalBlocks.count >= (initial?.blocks.count ?? 0), !finalBlocks.isEmpty {
                return ParsedArticleContent(blocks: finalBlocks, leadImage: mergedLead, hasFullBody: true)
            }
            if let initial, !initial.blocks.isEmpty {
                return ParsedArticleContent(blocks: initial.blocks, leadImage: mergedLead, hasFullBody: initial.hasFullBody)
            }
            return ParsedArticleContent(blocks: finalBlocks, leadImage: mergedLead, hasFullBody: parsed.hasFullBody)
        } catch {
            return initial ?? ParsedArticleContent(blocks: [], leadImage: nil, hasFullBody: false)
        }
    }

    // MARK: - 内部解析辅助

    private static func decodeHTML(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gb)) ?? String(decoding: data, as: UTF8.self)
    }

    private static func extractMainContainer(from html: String) -> String {
        let patterns = [
            #"(?is)<article\b[^>]*>([\s\S]*?)</article>"#,
            #"(?is)<div\b[^>]*(?:id|class)="[^"]*(?:post_content|news-content|article-content|article_content|left_zw|newstext|entry-content|news-detail|detail-content|main-content)[^"]*"[^>]*>([\s\S]*?)</div>\s*(?:<div\b[^>]*(?:comment|footer|related|share)|</section>|</main>)"#,
            #"(?is)<main\b[^>]*>([\s\S]*?)</main>"#,
            #"(?is)<body\b[^>]*>([\s\S]*?)</body>"#
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
               m.range(at: 1).location != NSNotFound {
                let candidate = (html as NSString).substring(with: m.range(at: 1))
                if candidate.count > 260 { return candidate }
            }
        }
        return html
    }

    private static func stripNoise(_ html: String) -> String {
        var s = html
        for tag in ["script", "style", "noscript", "svg", "nav", "footer", "aside", "form"] {
            s = s.replacingOccurrences(of: #"(?is)<\#(tag)\b[^>]*>[\s\S]*?</\#(tag)>"#, with: "", options: .regularExpression)
        }
        return s
    }

    private static func extractImages(from html: String, baseURL: URL) -> [URL] {
        guard let re = try? NSRegularExpression(pattern: #"(?is)<img\b([^>]+)>"#) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            extractImgURL(attrs: ns.substring(with: m.range(at: 1)), baseURL: baseURL)
        }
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

    private static func extractImgURL(attrs: String, baseURL: URL) -> URL? {
        let raw = extractAttr("data-original", from: attrs)
            ?? extractAttr("data-src", from: attrs)
            ?? extractAttr("data-lazy-src", from: attrs)
            ?? extractAttr("src", from: attrs)
        guard let raw, !raw.hasPrefix("data:"), !raw.lowercased().contains("spacer.gif"),
              !raw.lowercased().contains("emoji"), !raw.lowercased().contains("avatar") else { return nil }
        return resolveURL(raw, baseURL: baseURL)
    }

    private static func extractMeta(_ property: String, from html: String) -> String? {
        let p = #"(?is)<meta\b[^>]*(?:property|name)=["']\#(NSRegularExpression.escapedPattern(for: property))["'][^>]*content=["']([^"']+)["']"#
        if let re = try? NSRegularExpression(pattern: p),
           let m = re.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
           m.range(at: 1).location != NSNotFound {
            return decodeEntities((html as NSString).substring(with: m.range(at: 1)))
        }
        return nil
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
            || h.contains("vimeo.com") || h.contains("twitch.tv") || h.contains("iqiyi.com")
            || h.contains("qq.com") || p.contains("player") || p.contains("video")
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

// MARK: - 轻量内嵌视频播放器（支持 iframe 视频）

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
                VideoPlayer(player: player)
                    .frame(height: 220)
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
                            .padding(.horizontal, 16).padding(.vertical, 10)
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
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

// MARK: - 原生快讯阅读页

struct NewsArticleReaderView: View {
    let article: NewsArticle
    var onOpenBiliURL: ((URL) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var content: ParsedArticleContent?
    @State private var loading = true
    @State private var fontScale: CGFloat = 1.0
    @State private var previewImageURL: URL?
    @State private var showOriginalWeb = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 来源与时间
                    HStack(spacing: 8) {
                        Text(article.source.publisher)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(DS.Palette.brass.opacity(0.14))
                        Text(article.published.formatted(.dateTime.month().day().hour().minute()))
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        if loading {
                            ProgressView().controlSize(.small)
                        }
                    }

                    // 标题
                    Text(article.title)
                        .font(.system(size: 20 * fontScale, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                        .fixedSize(horizontal: false, vertical: true)

                    // 封面头图（若正文第一块不是同一张图）
                    if let lead = content?.leadImage ?? article.coverURL,
                       !blocksContainImage(lead) {
                        articleImageView(url: lead, caption: nil)
                    }

                    Divider()

                    // 原生图文视频正文流
                    if let blocks = content?.blocks, !blocks.isEmpty {
                        ForEach(blocks) { block in
                            blockView(block)
                        }
                    } else if loading {
                        VStack(spacing: 10) {
                            ProgressView("正在提取正文、图片与视频…")
                                .font(.subheadline)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("该站点暂未开放静态正文抓取，可直接用下方原网页查看完整图文。")
                                .font(.subheadline)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    Divider().padding(.top, 8)

                    // 底部原网页兜底入口
                    HStack(spacing: 12) {
                        Button {
                            showOriginalWeb = true
                        } label: {
                            Label("查看原网页", systemImage: "safari")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(DS.Palette.card)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await loadArticle() }
                        } label: {
                            Label("重新提取", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DS.Palette.brass)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 42)
                                .background(DS.Palette.card)
                                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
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
                    } label: {
                        Image(systemName: "textformat.size")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .studyToneColorScheme()
        .task(id: article.id) {
            await loadArticle()
        }
        .sheet(isPresented: $showOriginalWeb) {
            SafariFallbackSheet(url: article.url).ignoresSafeArea()
        }
        .fullScreenCover(item: Binding(
            get: { previewImageURL.map { IdentifiableURL(url: $0) } },
            set: { previewImageURL = $0?.url }
        )) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                AsyncImage(url: item.url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    default:
                        ProgressView().tint(.white)
                    }
                }
                Button { previewImageURL = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .padding(18)
                }
            }
        }
    }

    private func loadArticle() async {
        loading = true
        if let raw = article.summaryHTML, !raw.isEmpty {
            let quick = NewsArticleExtractor.parseFragment(raw, baseURL: article.url)
            if !quick.blocks.isEmpty {
                content = quick
            }
        }
        let full = await NewsArticleExtractor.fetchFullArticle(url: article.url, fallbackHTML: article.summaryHTML)
        content = full
        loading = false
    }

    private func blocksContainImage(_ url: URL) -> Bool {
        (content?.blocks ?? []).contains {
            if case .image(_, let u, _) = $0 { return u == url }
            return false
        }
    }

    @ViewBuilder
    private func blockView(_ block: ArticleBlock) -> some View {
        switch block {
        case .heading(_, let text):
            HStack(spacing: 8) {
                Rectangle().fill(DS.Palette.brass).frame(width: 3, height: 16)
                Text(text)
                    .font(.system(size: 16.5 * fontScale, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
            }
            .padding(.top, 6)

        case .paragraph(_, let text):
            Text(text)
                .font(.system(size: 15.5 * fontScale))
                .foregroundStyle(DS.Palette.text1)
                .lineSpacing(6)
                .textSelection(.enabled)

        case .quote(_, let text):
            Text(text)
                .font(.system(size: 14.5 * fontScale))
                .foregroundStyle(DS.Palette.text2)
                .lineSpacing(5)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.card)
                .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 3) }

        case .image(_, let url, let caption):
            articleImageView(url: url, caption: caption)

        case .video(_, let url, let direct):
            VStack(alignment: .leading, spacing: 6) {
                if direct {
                    DirectVideoBox(url: url)
                } else {
                    EmbeddedVideoFrame(url: url)
                        .frame(height: 220)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                if BiliLink.allows(url), let onOpenBiliURL {
                    Button {
                        dismiss()
                        onOpenBiliURL(url)
                    } label: {
                        Label("在内置 B 站播放器打开此视频", systemImage: "play.rectangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func articleImageView(url: URL, caption: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .onTapGesture { previewImageURL = url }
                case .failure:
                    EmptyView()
                default:
                    ZStack {
                        DS.Palette.card3
                        ProgressView().controlSize(.small)
                    }
                    .frame(height: 160)
                }
            }
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
