import SwiftUI
import AVFoundation
import Compression

// MARK: - 原生自研 B 站本地播放器数据模型（直连官方流 + 真实弹幕 + 多清晰度 + 倍速 + 全屏）

struct BiliQualityOption: Identifiable, Hashable, Sendable {
    let qn: Int
    let label: String
    var id: Int { qn }
}

struct BiliPageEpisode: Identifiable, Hashable, Sendable {
    let cid: Int
    let page: Int
    let part: String
    let duration: Int
    var id: Int { cid }
}

struct BiliDanmakuItem: Identifiable, Sendable {
    let id: Int
    let time: Double        // 秒
    let text: String
    let colorHex: UInt32
    let track: Int          // 0...5 弹幕轨道
}

struct BiliCommentItem: Identifiable, Sendable {
    let id: Int64
    let author: String
    let avatarURL: URL?
    let content: String
    let likes: Int
    let location: String
    let timeText: String
    let subReplies: [String]
}

struct BiliVideoDetail: Sendable {
    let aid: Int64
    let bvid: String
    let title: String
    let desc: String
    let author: String
    let views: Int
    let likes: Int
    let coins: Int
    let pages: [BiliPageEpisode]
}

// MARK: - B 站原生直链与弹幕解析客户端

enum BiliNativeStreamClient {
    static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 24
        return URLSession(configuration: cfg)
    }()

    static func fetchVideoDetail(bvid: String) async -> BiliVideoDetail? {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/view?bvid=\(bvid)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = root["data"] as? [String: Any] else { return nil }
            let aid = (d["aid"] as? Int64) ?? Int64(d["aid"] as? Int ?? 0)
            let title = (d["title"] as? String) ?? ""
            let desc = (d["desc"] as? String) ?? ""
            let owner = d["owner"] as? [String: Any]
            let author = (owner?["name"] as? String) ?? "UP 主"
            let stat = d["stat"] as? [String: Any]
            let views = stat?["view"] as? Int ?? 0
            let likes = stat?["like"] as? Int ?? 0
            let coins = stat?["coin"] as? Int ?? 0

            var eps: [BiliPageEpisode] = []
            if let rawPages = d["pages"] as? [[String: Any]] {
                for p in rawPages {
                    if let cid = p["cid"] as? Int {
                        eps.append(BiliPageEpisode(
                            cid: cid,
                            page: p["page"] as? Int ?? (eps.count + 1),
                            part: (p["part"] as? String) ?? "P\(eps.count + 1)",
                            duration: p["duration"] as? Int ?? 0
                        ))
                    }
                }
            }
            if eps.isEmpty, let cid = d["cid"] as? Int {
                eps.append(BiliPageEpisode(cid: cid, page: 1, part: title, duration: d["duration"] as? Int ?? 0))
            }
            return BiliVideoDetail(aid: aid, bvid: bvid, title: title, desc: desc, author: author, views: views, likes: likes, coins: coins, pages: eps)
        } catch {
            return nil
        }
    }

    static func fetchComments(aid: Int64, cookie: String = "") async -> [BiliCommentItem] {
        guard aid > 0,
              let url = URL(string: "https://api.bilibili.com/x/v2/reply?type=1&oid=\(aid)&sort=2&pn=1&ps=20") else { return [] }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let list = d["replies"] as? [[String: Any]] else { return [] }

            let fmt = DateFormatter()
            fmt.dateFormat = "MM-dd HH:mm"

            return list.compactMap { row -> BiliCommentItem? in
                guard let rpid = (row["rpid"] as? Int64) ?? (row["rpid"] as? Int).map(Int64.init),
                      let member = row["member"] as? [String: Any],
                      let contentObj = row["content"] as? [String: Any],
                      let msg = contentObj["message"] as? String, !msg.isEmpty else { return nil }
                let uname = (member["uname"] as? String) ?? "用户"
                let avatarRaw = ((member["avatar"] as? String) ?? "").replacingOccurrences(of: "http://", with: "https://")
                let likes = row["like"] as? Int ?? 0
                let ctime = TimeInterval(row["ctime"] as? Int ?? 0)
                let tText = ctime > 0 ? fmt.string(from: Date(timeIntervalSince1970: ctime)) : ""
                let ctrl = row["reply_control"] as? [String: Any]
                let loc = (ctrl?["location"] as? String) ?? ""
                var subs: [String] = []
                if let rawSubs = row["replies"] as? [[String: Any]] {
                    for s in rawSubs.prefix(2) {
                        let su = ((s["member"] as? [String: Any])?["uname"] as? String) ?? ""
                        let sm = ((s["content"] as? [String: Any])?["message"] as? String) ?? ""
                        if !sm.isEmpty { subs.append("\(su)：\(sm)") }
                    }
                }
                return BiliCommentItem(
                    id: rpid, author: uname, avatarURL: URL(string: avatarRaw),
                    content: msg, likes: likes, location: loc, timeText: tText, subReplies: subs
                )
            }
        } catch {
            return []
        }
    }

    static func fetchRelatedVideos(bvid: String) async -> [BiliFeedVideo] {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/archive/related?bvid=\(bvid)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["data"] as? [[String: Any]] else { return [] }
            return list.prefix(16).compactMap { row -> BiliFeedVideo? in
                guard let bv = row["bvid"] as? String, !bv.isEmpty,
                      let title = row["title"] as? String, !title.isEmpty else { return nil }
                var picStr = (row["pic"] as? String ?? "")
                if picStr.hasPrefix("//") { picStr = "https:" + picStr }
                else if picStr.hasPrefix("http://") { picStr = "https://" + picStr.dropFirst(7) }
                let owner = row["owner"] as? [String: Any]
                let stat = row["stat"] as? [String: Any]
                return BiliFeedVideo(
                    bvid: bv,
                    title: title,
                    coverURL: URL(string: picStr),
                    author: (owner?["name"] as? String) ?? "UP 主",
                    durationSec: row["duration"] as? Int ?? 0,
                    views: stat?["view"] as? Int ?? 0,
                    likes: stat?["like"] as? Int ?? 0,
                    tag: (row["tname"] as? String) ?? ""
                )
            }
        } catch {
            return []
        }
    }

    static func fetchPlayStream(bvid: String, cid: Int, qn: Int, cookie: String = "") async -> (url: URL, actualQN: Int, qualities: [BiliQualityOption])? {
        let endpoint = "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)&qn=\(qn)&fnval=1&platform=html5&high_quality=1"
        guard let url = URL(string: endpoint) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/video/\(bvid)", forHTTPHeaderField: "Referer")
        if !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let durl = d["durl"] as? [[String: Any]],
                  let first = durl.first,
                  let rawStream = first["url"] as? String,
                  let streamURL = URL(string: rawStream.replacingOccurrences(of: "http://", with: "https://")) else { return nil }

            let actualQN = d["quality"] as? Int ?? qn
            let qList = d["accept_quality"] as? [Int] ?? [80, 64, 32, 16]
            let qDesc = d["accept_description"] as? [String] ?? []
            var options: [BiliQualityOption] = []
            for (idx, code) in qList.enumerated() {
                if code > 80 { continue } // 免登录 HTML5 MP4 最高稳定支持 1080P (80)
                let label = idx < qDesc.count ? qDesc[idx] : qualityName(code)
                options.append(BiliQualityOption(qn: code, label: label))
            }
            if options.isEmpty {
                options = [
                    BiliQualityOption(qn: 80, label: "1080P 高清"),
                    BiliQualityOption(qn: 64, label: "720P 高清"),
                    BiliQualityOption(qn: 32, label: "480P 清晰"),
                    BiliQualityOption(qn: 16, label: "360P 流畅")
                ]
            }
            return (streamURL, actualQN, options)
        } catch {
            return nil
        }
    }

    static func fetchDanmaku(cid: Int) async -> [BiliDanmakuItem] {
        guard let url = URL(string: "https://comment.bilibili.com/\(cid).xml") else { return [] }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            let xmlText: String
            if let plain = String(data: data, encoding: .utf8), plain.contains("<d ") {
                xmlText = plain
            } else if let inflated = inflateRawDeflate(data), let s = String(data: inflated, encoding: .utf8) {
                xmlText = s
            } else {
                return []
            }
            return parseDanmakuXML(xmlText)
        } catch {
            return []
        }
    }

    private static func inflateRawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let maxCap = max(data.count * 12, 262_144)
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: maxCap)
        defer { dst.deallocate() }
        let decodedSize = data.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(dst, maxCap, base, data.count, nil, COMPRESSION_ZLIB)
        }
        guard decodedSize > 0 else { return nil }
        return Data(bytes: dst, count: decodedSize)
    }

    private static func parseDanmakuXML(_ xml: String) -> [BiliDanmakuItem] {
        let pattern = #"<d p="([^"]+)">([^<]+)</d>"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = xml as NSString
        let matches = re.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var out: [BiliDanmakuItem] = []
        out.reserveCapacity(min(matches.count, 500))
        for (idx, m) in matches.prefix(500).enumerated() {
            let pStr = ns.substring(with: m.range(at: 1))
            let rawText = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawText.isEmpty else { continue }
            let parts = pStr.split(separator: ",")
            guard parts.count >= 4, let time = Double(parts[0]) else { continue }
            let color = UInt32(parts[3]) ?? 0xFFFFFF
            out.append(BiliDanmakuItem(id: idx, time: time, text: rawText, colorHex: color, track: idx % 6))
        }
        return out.sorted { $0.time < $1.time }
    }

    private static func qualityName(_ qn: Int) -> String {
        switch qn {
        case 80: return "1080P 高清"
        case 64: return "720P 高清"
        case 32: return "480P 清晰"
        default: return "360P 流畅"
        }
    }
}

// MARK: - 原生 AVPlayerLayer 容器（支持零黑边/等比自适应与自绘控件叠层）

private struct AVPlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let fillMode: AVLayerVideoGravity

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let v = PlayerContainerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = fillMode
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        uiView.playerLayer.videoGravity = fillMode
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - 120Hz CoreAnimation GPU 硬件合成丝滑弹幕引擎（零主线程卡顿）

private struct BiliDanmakuOverlay: UIViewRepresentable {
    let items: [BiliDanmakuItem]
    let currentTime: Double
    let isPlaying: Bool
    let enabled: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let coord = context.coordinator
        guard enabled else {
            coord.clear(in: view)
            return
        }

        // 同步 CoreAnimation 暂停/恢复状态
        coord.setPaused(!isPlaying, on: view.layer)

        // 若发生大幅拖动进度条（回跳或跨跳 > 2.5s），清空旧轨道并重置游标
        if abs(currentTime - coord.lastTime) > 2.5 {
            coord.clear(in: view)
            coord.firedIDs.removeAll()
        }
        coord.lastTime = currentTime

        guard isPlaying, view.bounds.width > 40 else { return }

        // 仅发射当前时间窗口内的新弹幕，交给 GPU CABasicAnimation 120Hz 独立平移
        let due = items.filter { item in
            item.time >= currentTime - 0.35 && item.time <= currentTime + 0.25 && !coord.firedIDs.contains(item.id)
        }.prefix(8)

        for item in due {
            coord.firedIDs.insert(item.id)
            coord.launch(item: item, in: view)
        }
    }

    final class Coordinator {
        var firedIDs = Set<Int>()
        var lastTime: Double = 0
        private var isLayerPaused = false

        func clear(in view: UIView) {
            view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            if isLayerPaused {
                view.layer.speed = 1.0
                view.layer.timeOffset = 0
                view.layer.beginTime = 0
                isLayerPaused = false
            }
        }

        func setPaused(_ paused: Bool, on layer: CALayer) {
            guard paused != isLayerPaused else { return }
            isLayerPaused = paused
            if paused {
                let pausedTime = layer.convertTime(CACurrentMediaTime(), from: nil)
                layer.speed = 0.0
                layer.timeOffset = pausedTime
            } else {
                let pausedTime = layer.timeOffset
                layer.speed = 1.0
                layer.timeOffset = 0.0
                layer.beginTime = 0.0
                let sincePause = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
                layer.beginTime = sincePause
            }
        }

        func launch(item: BiliDanmakuItem, in view: UIView) {
            let w = view.bounds.width
            let maxY = max(44, view.bounds.height * 0.52) // 仅占上半区，不挡底部字幕
            let trackCount = max(3, Int(maxY / 22))
            let yPos = CGFloat(item.track % trackCount) * 22 + 8

            let textLayer = CATextLayer()
            textLayer.contentsScale = UIScreen.main.scale
            let font = UIFont.systemFont(ofSize: 13.5, weight: .bold)
            textLayer.font = font
            textLayer.fontSize = 13.5
            textLayer.string = item.text
            let rgb = item.colorHex == 0 ? 0xFFFFFF : item.colorHex
            textLayer.foregroundColor = UIColor(
                red: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255,
                alpha: 0.92
            ).cgColor
            textLayer.shadowColor = UIColor.black.cgColor
            textLayer.shadowOpacity = 0.85
            textLayer.shadowOffset = CGSize(width: 1, height: 1)
            textLayer.shadowRadius = 1.2

            let textSize = (item.text as NSString).size(withAttributes: [.font: font])
            let tw = ceil(textSize.width) + 8
            let th = ceil(textSize.height) + 4
            textLayer.frame = CGRect(x: w + 12, y: yPos, width: tw, height: th)
            view.layer.addSublayer(textLayer)

            let anim = CABasicAnimation(keyPath: "position.x")
            anim.fromValue = w + tw / 2 + 12
            anim.toValue = -tw / 2 - 16
            anim.duration = 6.8
            anim.isRemovedOnCompletion = true
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak textLayer] in
                textLayer?.removeFromSuperlayer()
            }
            textLayer.add(anim, forKey: "dmSlide")
            CATransaction.commit()
        }
    }
}

// MARK: - B 站本地自研全功能播放器页面

struct BiliLocalPlayerView: View {
    let bvid: String
    let fallbackTitle: String
    let fallbackAuthor: String

    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var player = AVPlayer()
    @State private var detail: BiliVideoDetail?
    @State private var selectedEpisode: BiliPageEpisode?
    @State private var qualities: [BiliQualityOption] = []
    @State private var currentQN: Int = 64
    @State private var danmakuList: [BiliDanmakuItem] = []

    @State private var loading = true
    @State private var errorMsg: String?
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var duration: Double = 1
    @State private var isScrubbing = false
    @State private var playbackRate: Float = 1.0
    @State private var danmakuEnabled = true
    @State private var showControls = true
    @State private var isFullscreen = false
    @State private var fillMode: AVLayerVideoGravity = .resizeAspect
    @State private var showWebFallback = false
    @ObservedObject private var offlineCache = BiliOfflineCacheStore.shared
    @State private var activeStreamURL: URL? = nil
    @State private var activeStreamHeaders: [String: String] = [:]
    @State private var activeBVID: String = ""
    @State private var activeFallbackTitle: String = ""
    @State private var activeFallbackAuthor: String = ""
    @State private var isLongPress2x = false
    @State private var dragSeekHint: String? = nil
    @State private var dragBaseTime: Double? = nil
    @State private var likedState = false
    @State private var coinedState = false
    @State private var watchLaterState = false
    @State private var actionToast: String? = nil
    @State private var infoTab: Int = 0 // 0 = 简介, 1 = 评论
    @State private var comments: [BiliCommentItem] = []
    @State private var loadingComments = false
    @State private var newCommentText: String = ""
    @State private var sendingComment: Bool = false
    @State private var relatedVideos: [BiliFeedVideo] = []
    @ObservedObject private var biliAuth = BiliAuthStore.shared

    private var curBVID: String { activeBVID.isEmpty ? bvid : activeBVID }
    private var curFallbackTitle: String { activeFallbackTitle.isEmpty ? fallbackTitle : activeFallbackTitle }
    private var curFallbackAuthor: String { activeFallbackAuthor.isEmpty ? fallbackAuthor : activeFallbackAuthor }

    private let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    private let progressTimer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            if isFullscreen {
                // 真横屏全屏影院模式（即使 App 锁定竖屏也 100% 90° 横屏宽屏观影）
                GeometryReader { geo in
                    let isLandscapeDevice = geo.size.width > geo.size.height
                    playerViewport
                        .frame(
                            width: isLandscapeDevice ? geo.size.width : geo.size.height,
                            height: isLandscapeDevice ? geo.size.height : geo.size.width
                        )
                        .rotationEffect(isLandscapeDevice ? .zero : .degrees(90))
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .background(Color.black.ignoresSafeArea())
                .ignoresSafeArea()
            } else {
                VStack(spacing: 0) {
                    topBar
                    playerViewport
                        .frame(maxWidth: .infinity)
                        .frame(height: 236)
                        .background(Color.black)
                    videoInfoScroll
                }
                .background(DS.Palette.canvas.ignoresSafeArea())
            }
        }
        .statusBarHidden(isFullscreen)
        .task {
            configureAudioSessionForPlayback()
            await loadVideoAndPlay(seekTo: 0)
        }
        .onReceive(progressTimer) { _ in
            guard !isScrubbing else { return }
            let t = player.currentTime().seconds
            if t.isFinite && t >= 0 { currentTime = t }
            if let d = player.currentItem?.duration.seconds, d.isFinite && d > 0 {
                duration = d
            }
            isPlaying = (player.timeControlStatus == .playing)
        }
        .onDisappear {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        .fullScreenCover(isPresented: $showWebFallback) {
            if let url = URL(string: "https://m.bilibili.com/video/\(bvid)") {
                BiliPlayer(space: store.spaceID, start: url)
                    .environmentObject(store)
                    .studyToneColorScheme()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.control) {
            Button {
                player.pause()
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                    .frame(width: 36, height: 36)
                    .studyPanel(DS.Palette.card3)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("本地原生播放器")
                    .font(DS.Typography.tag)
                    .foregroundStyle(DS.Palette.brass)
                Text(detail?.title ?? fallbackTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            // B 站视频离线缓存下载按钮
            Button {
                DSHaptics.tap()
                let bv = curBVID
                if offlineCache.isCached(bv) {
                    offlineCache.delete(bvid: bv)
                } else if let sURL = activeStreamURL {
                    Task {
                        await offlineCache.download(
                            bvid: bv,
                            title: detail?.title ?? activeFallbackTitle,
                            author: detail?.author ?? activeFallbackAuthor,
                            streamURL: sURL,
                            headers: activeStreamHeaders
                        )
                    }
                }
            } label: {
                let bv = curBVID
                HStack(spacing: DS.Spacing.xs) {
                    if offlineCache.downloadingBvid == bv {
                        ProgressView().scaleEffect(0.65)
                        Text("缓存中")
                    } else if offlineCache.isCached(bv) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Palette.success)
                        Text("已缓存")
                    } else {
                        Image(systemName: "arrow.down.circle")
                        Text("下载")
                    }
                }
                .font(DS.Typography.micro.weight(.semibold))
                .foregroundStyle(offlineCache.isCached(bv) ? DS.Palette.success : DS.Palette.brass)
                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.tight)
                .studyPanel(DS.Palette.card3)
            }
            .buttonStyle(.plain)
            .disabled(activeStreamURL == nil && !offlineCache.isCached(curBVID))

            Button {
                player.pause()
                showWebFallback = true
            } label: {
                Text("网页兜底")
                    .font(DS.Typography.micro.weight(.semibold))
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.tight)
                    .studyPanel(DS.Palette.card3)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.sm)
        .background(DS.Palette.card)
        .overlay(alignment: .bottom) { Rectangle().fill(DS.Palette.separator).frame(height: 1) }
    }

    private var playerViewport: some View {
        ZStack {
            AVPlayerSurface(player: player, fillMode: fillMode)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    togglePlay()
                }
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
                }
                .onLongPressGesture(minimumDuration: 0.4, pressing: { pressing in
                    if pressing && isPlaying {
                        isLongPress2x = true
                        player.rate = 2.0
                    } else if isLongPress2x {
                        isLongPress2x = false
                        if isPlaying { player.rate = playbackRate }
                    }
                }, perform: {})
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onChanged { val in
                            guard abs(val.translation.width) > abs(val.translation.height) else { return }
                            if dragBaseTime == nil { dragBaseTime = currentTime; isScrubbing = true }
                            let deltaSec = Double(val.translation.width) * 0.28
                            let target = min(max(0, (dragBaseTime ?? currentTime) + deltaSec), max(1, duration))
                            currentTime = target
                            dragSeekHint = "\(formatTime(target)) / \(formatTime(duration))"
                        }
                        .onEnded { _ in
                            if dragBaseTime != nil {
                                let cm = CMTime(seconds: currentTime, preferredTimescale: 600)
                                player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                                dragBaseTime = nil
                                isScrubbing = false
                                dragSeekHint = nil
                            }
                        }
                )

            // 真实 120Hz CoreAnimation 滚动弹幕层
            BiliDanmakuOverlay(items: danmakuList, currentTime: currentTime, isPlaying: isPlaying, enabled: danmakuEnabled)

            if isLongPress2x {
                VStack {
                    Text("▶▶ 2.0x 倍速快进中")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.xs)
                        .background(DS.Palette.brass)
                        .padding(.top, DS.Spacing.md)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if let hint = dragSeekHint {
                Text(hint)
                    .font(DS.Typography.body.monospaced().weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.sm)
                    .background(Color.black.opacity(0.75))
                    .allowsHitTesting(false)
            }

            if loading {
                VStack(spacing: DS.Spacing.sm) {
                    ProgressView().tint(DS.Palette.brass)
                    Text("正在解析本地高清流与弹幕…")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(DS.Spacing.md)
                .background(Color.black.opacity(0.65))
            }

            if let errorMsg, !loading {
                VStack(spacing: DS.Spacing.control) {
                    Text(errorMsg)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    HStack(spacing: DS.Spacing.control) {
                        Button("重试解析") {
                            Task { await loadVideoAndPlay(seekTo: currentTime) }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                        .background(DS.Palette.brass)

                        Button("使用内置网页播放") {
                            showWebFallback = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                        .background(Color.white.opacity(0.2))
                    }
                }
                .padding(DS.Layout.gutter)
                .background(Color.black.opacity(0.78))
            }

            if showControls && !loading && errorMsg == nil {
                controlsOverlay
            }
        }
    }

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // 顶部控制条（全屏返回 + 清晰度 + 倍速 + 弹幕开关）
            HStack(spacing: DS.Spacing.sm) {
                if isFullscreen {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { isFullscreen = false }
                    } label: {
                        Image(systemName: "chevron.backward")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(DS.Spacing.sm)
                    }
                    Text(detail?.title ?? fallbackTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer()

                // 弹幕开关
                Button {
                    DSHaptics.tap()
                    danmakuEnabled.toggle()
                } label: {
                    HStack(spacing: DS.Spacing.xxs) {
                        Image(systemName: danmakuEnabled ? "captions.bubble.fill" : "captions.bubble")
                        Text(danmakuEnabled ? "弹幕开" : "弹幕关")
                    }
                    .font(DS.Typography.micro.weight(.bold))
                    .foregroundStyle(danmakuEnabled ? DS.Palette.brass : .white.opacity(0.75))
                    .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xs)
                    .background(Color.black.opacity(0.55))
                }
                .buttonStyle(.plain)

                // 倍速选择
                Menu {
                    ForEach(rates, id: \.self) { r in
                        Button(String(format: "%.2gx", r)) {
                            playbackRate = r
                            if isPlaying { player.rate = r }
                        }
                    }
                } label: {
                    Text(String(format: "%.2gx", playbackRate))
                        .font(DS.Typography.micro.monospaced().weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xs)
                        .background(Color.black.opacity(0.55))
                }

                // 清晰度选择
                if !qualities.isEmpty {
                    Menu {
                        ForEach(qualities) { q in
                            Button(q.qn == currentQN ? "✓ \(q.label)" : q.label) {
                                guard q.qn != currentQN else { return }
                                currentQN = q.qn
                                let resume = currentTime
                                Task { await switchStreamQuality(qn: q.qn, seekTo: resume) }
                            }
                        }
                    } label: {
                        Text(qualities.first(where: { $0.qn == currentQN })?.label ?? "清晰度")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xs)
                            .background(Color.black.opacity(0.55))
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.control).padding(.top, DS.Spacing.sm)
            .background(LinearGradient(colors: [Color.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom))

            Spacer()

            // 中部：快退 10s / 播放暂停 / 快进 10s
            HStack(spacing: 28) {
                Button { seekBy(-10) } label: {
                    Image(systemName: "gobackward.10")
                        .font(DS.Typography.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(DS.Spacing.control)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)

                Button { togglePlay() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(DS.Typography.display.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 52, height: 52)
                        .background(DS.Palette.brass, in: Circle())
                }
                .buttonStyle(.plain)

                Button { seekBy(10) } label: {
                    Image(systemName: "goforward.10")
                        .font(DS.Typography.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(DS.Spacing.control)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            // 底部进度条 + 时间 + 画面比例 + 全屏
            HStack(spacing: DS.Spacing.sm) {
                Text(formatTime(currentTime))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(.white)

                Slider(value: $currentTime, in: 0...max(1, duration), onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        let target = CMTime(seconds: currentTime, preferredTimescale: 600)
                        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                })
                .tint(DS.Palette.brass)

                Text(formatTime(duration))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))

                Button {
                    fillMode = (fillMode == .resizeAspect) ? .resizeAspectFill : .resizeAspect
                } label: {
                    Image(systemName: fillMode == .resizeAspect ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(DS.Spacing.xs)
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    withAnimation(.easeInOut(duration: 0.22)) { isFullscreen.toggle() }
                } label: {
                    Image(systemName: isFullscreen ? "arrow.down.forward.and.arrow.up.backward" : "viewfinder")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(DS.Spacing.xs)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, DS.Spacing.control).padding(.bottom, DS.Spacing.sm).padding(.top, DS.Spacing.xs)
            .background(LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var videoInfoScroll: some View {
        VStack(spacing: 0) {
            // 简介 / 评论区原生分段切换栏
            HStack(spacing: 0) {
                Button {
                    DSHaptics.tap(); infoTab = 0
                } label: {
                    Text("简介")
                        .font(.subheadline.weight(infoTab == 0 ? .bold : .medium))
                        .foregroundStyle(infoTab == 0 ? DS.Palette.brass : DS.Palette.text3)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .overlay(alignment: .bottom) {
                            if infoTab == 0 { Rectangle().fill(DS.Palette.brass).frame(height: 2) }
                        }
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap(); infoTab = 1
                    if comments.isEmpty, let aid = detail?.aid, aid > 0 {
                        Task { await loadComments(aid: aid) }
                    }
                } label: {
                    Text(comments.isEmpty ? "评论区" : "评论区 (\(comments.count))")
                        .font(.subheadline.weight(infoTab == 1 ? .bold : .medium))
                        .foregroundStyle(infoTab == 1 ? DS.Palette.brass : DS.Palette.text3)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .overlay(alignment: .bottom) {
                            if infoTab == 1 { Rectangle().fill(DS.Palette.brass).frame(height: 2) }
                        }
                }
                .buttonStyle(.plain)
            }
            .background(DS.Palette.card)
            .overlay(alignment: .bottom) { Rectangle().fill(DS.Palette.separator).frame(height: 0.8) }

            if infoTab == 1 {
                commentsScroll
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        // 标题与 UP 主信息
                        DSCard(padding: DS.Layout.gutter) {
                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                Text(detail?.title ?? fallbackTitle)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(DS.Palette.text1)
                                HStack(spacing: DS.Spacing.control) {
                                    Label(detail?.author ?? fallbackAuthor, systemImage: "person.circle.fill")
                                        .foregroundStyle(DS.Palette.brass)
                                    if let d = detail {
                                        Label("\(d.views)", systemImage: "play.circle")
                                        Label("\(d.likes)", systemImage: "hand.thumbsup")
                                    }
                                    Spacer()
                                    if biliAuth.isLoggedIn {
                                        Button {
                                            DSHaptics.tap()
                                            Task {
                                                if await biliAuth.likeVideo(bvid: bvid) {
                                                    likedState = true
                                                }
                                            }
                                        } label: {
                                            Label(likedState ? "已赞" : "点赞", systemImage: likedState ? "hand.thumbsup.fill" : "hand.thumbsup")
                                                .foregroundStyle(likedState ? DS.Palette.accent : DS.Palette.brass)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Text("弹幕 \(danmakuList.count)")
                                        .foregroundStyle(DS.Palette.cold)
                                }
                                .font(DS.Typography.micro.monospaced())
                                .foregroundStyle(DS.Palette.text3)

                                // 官方同款 4 列一键三连 + 分享互动条
                                HStack(spacing: 0) {
                                    interactBtn(icon: likedState ? "hand.thumbsup.fill" : "hand.thumbsup",
                                                label: likedState ? "已点赞" : "点赞",
                                                active: likedState) {
                                        guard biliAuth.isLoggedIn else { actionToast = "请先在 B 站页右上角扫码登录"; return }
                                        Task {
                                            if await biliAuth.likeVideo(bvid: curBVID) {
                                                likedState = true
                                                actionToast = "点赞成功！"
                                            }
                                        }
                                    }
                                    interactBtn(icon: coinedState ? "centsign.circle.fill" : "centsign.circle",
                                                label: coinedState ? "已投币" : "投币",
                                                active: coinedState) {
                                        guard biliAuth.isLoggedIn else { actionToast = "请先扫码登录 B 站再投币"; return }
                                        Task {
                                            if await biliAuth.coinVideo(bvid: curBVID) {
                                                coinedState = true
                                                likedState = true
                                                actionToast = "投币成功！"
                                            }
                                        }
                                    }
                                    interactBtn(icon: watchLaterState ? "star.fill" : "star",
                                                label: watchLaterState ? "已存稍后" : "稍后再看",
                                                active: watchLaterState) {
                                        guard biliAuth.isLoggedIn else { actionToast = "请先扫码登录 B 站"; return }
                                        Task {
                                            if await biliAuth.addToWatchLater(bvid: curBVID) {
                                                watchLaterState = true
                                                actionToast = "已加入 B 站稍后再看"
                                            }
                                        }
                                    }
                                    if let shareURL = URL(string: "https://www.bilibili.com/video/\(curBVID)") {
                                        ShareLink(item: shareURL) {
                                            VStack(spacing: DS.Spacing.xs) {
                                                Image(systemName: "square.and.arrow.up")
                                                    .font(DS.Typography.reading.weight(.semibold))
                                                Text("分享")
                                                    .font(DS.Typography.micro.weight(.medium))
                                            }
                                            .foregroundStyle(DS.Palette.text2)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.top, DS.Spacing.tight)

                                if let actionToast {
                                    Text(actionToast)
                                        .font(DS.Typography.micro.weight(.semibold))
                                        .foregroundStyle(DS.Palette.brass)
                                }

                                if let desc = detail?.desc, !desc.isEmpty {
                                    Divider()
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(DS.Palette.text2)
                                        .lineSpacing(4)
                                }
                            }
                        }

                        // 官方同款：相关推荐视频流（点击原地无缝切换播放）
                        if !relatedVideos.isEmpty {
                            LSSection(index: "02", title: "相关推荐", trailing: "\(relatedVideos.count) 条")
                            VStack(spacing: DS.Spacing.sm) {
                                ForEach(relatedVideos) { rv in
                                    Button {
                                        DSHaptics.tap()
                                        switchToVideo(rv)
                                    } label: {
                                        HStack(alignment: .top, spacing: DS.Spacing.control) {
                                            AsyncImage(url: rv.coverURL) { phase in
                                                if case .success(let img) = phase {
                                                    img.resizable().scaledToFill()
                                                } else {
                                                    DS.Palette.card3
                                                }
                                            }
                                            .frame(width: 112, height: 68)
                                            .clipped()
                                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 0.8))

                                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                                Text(rv.title)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(DS.Palette.text1)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                Text(rv.author)
                                                    .font(DS.Typography.micro)
                                                    .foregroundStyle(DS.Palette.text3)
                                                    .lineLimit(1)
                                                HStack(spacing: DS.Spacing.sm) {
                                                    Text("▶ \(rv.viewsText)")
                                                    Text(rv.durationText)
                                                }
                                                .font(DS.Typography.micro.monospaced())
                                                .foregroundStyle(DS.Palette.text4)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(DS.Spacing.sm)
                                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 多 P 分集切换
                        if let pages = detail?.pages, pages.count > 1 {
                            LSSection(index: "01", title: "分集选集", trailing: "共 \(pages.count) P")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.sm) {
                                    ForEach(pages) { ep in
                                        let active = (selectedEpisode?.cid == ep.cid)
                                        Button {
                                            DSHaptics.tap()
                                            selectedEpisode = ep
                                            Task { await switchEpisode(ep) }
                                        } label: {
                                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                                Text("P\(ep.page)")
                                                    .font(DS.Typography.micro.monospaced().weight(.bold))
                                                    .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text3)
                                                Text(ep.part)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text2)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: 140, alignment: .leading)
                                            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.sm)
                                            .background(active ? DS.Palette.brass.opacity(0.16) : DS.Palette.card)
                                            .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, DS.Spacing.page)
                    .padding(.vertical, DS.Spacing.md)
                }
            }
        }
    }

    private var commentsScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Spacing.control) {
                // 官方同款：发评论输入框
                HStack(spacing: DS.Spacing.sm) {
                    TextField(biliAuth.isLoggedIn ? "发一条友善的评论…" : "登录后可发表评论", text: $newCommentText)
                        .font(.caption)
                        .padding(.horizontal, DS.Spacing.control).frame(height: 36)
                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                        .disabled(!biliAuth.isLoggedIn || sendingComment)

                    Button {
                        guard let aid = detail?.aid, aid > 0 else { return }
                        let msg = newCommentText
                        sendingComment = true
                        Task {
                            let ok = await biliAuth.postComment(aid: aid, message: msg)
                            sendingComment = false
                            if ok {
                                newCommentText = ""
                                let mine = BiliCommentItem(
                                    id: Int64(Date().timeIntervalSince1970 * 1000),
                                    author: biliAuth.username,
                                    avatarURL: URL(string: biliAuth.credentials?.faceURL ?? ""),
                                    content: msg, likes: 0, location: "刚刚发送", timeText: "刚刚", subReplies: []
                                )
                                comments.insert(mine, at: 0)
                            }
                        }
                    } label: {
                        Text(sendingComment ? "发送中" : "发送")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, DS.Spacing.md).frame(height: 36)
                            .background(biliAuth.isLoggedIn && !newCommentText.trimmingCharacters(in: .whitespaces).isEmpty ? DS.Palette.brass : DS.Palette.card3)
                    }
                    .buttonStyle(.plain)
                    .disabled(!biliAuth.isLoggedIn || newCommentText.trimmingCharacters(in: .whitespaces).isEmpty || sendingComment)
                }

                if loadingComments && comments.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在加载热门评论…").font(.caption).foregroundStyle(DS.Palette.text3)
                        Spacer()
                    }
                    .padding(.vertical, 30)
                } else if comments.isEmpty {
                    VStack(spacing: DS.Spacing.sm) {
                        Text("暂无评论或接口限流")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text3)
                        if let aid = detail?.aid, aid > 0 {
                            Button("重新加载评论") {
                                Task { await loadComments(aid: aid) }
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(comments) { c in
                        DSCard(padding: DS.Spacing.control) {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                HStack(spacing: DS.Spacing.sm) {
                                    AsyncImage(url: c.avatarURL) { phase in
                                        if case .success(let img) = phase {
                                            img.resizable().scaledToFill()
                                        } else {
                                            DS.Palette.card3
                                        }
                                    }
                                    .frame(width: 26, height: 26)
                                    .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.author)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(DS.Palette.brass)
                                        HStack(spacing: DS.Spacing.tight) {
                                            Text(c.timeText)
                                            if !c.location.isEmpty { Text(c.location) }
                                        }
                                        .font(DS.Typography.micro)
                                        .foregroundStyle(DS.Palette.text4)
                                    }
                                    Spacer()
                                    Label("\(c.likes)", systemImage: "hand.thumbsup")
                                        .font(DS.Typography.micro.monospaced())
                                        .foregroundStyle(DS.Palette.text3)
                                }

                                Text(c.content)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineSpacing(4)

                                if !c.subReplies.isEmpty {
                                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                        ForEach(c.subReplies, id: \.self) { sub in
                                            Text(sub)
                                                .font(DS.Typography.small)
                                                .foregroundStyle(DS.Palette.text2)
                                                .lineLimit(2)
                                        }
                                    }
                                    .padding(DS.Spacing.sm)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(DS.Palette.card3)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.page)
            .padding(.vertical, DS.Spacing.md)
        }
    }

    private func loadComments(aid: Int64) async {
        loadingComments = true
        comments = await BiliNativeStreamClient.fetchComments(aid: aid, cookie: biliAuth.cookieHeader)
        loadingComments = false
    }

    private func configureAudioSessionForPlayback() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        try? audio.setActive(true)
    }

    // MARK: - 播放器控制逻辑

    private func interactBtn(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            VStack(spacing: DS.Spacing.xs) {
                Image(systemName: icon)
                    .font(DS.Typography.reading.weight(.semibold))
                Text(label)
                    .font(DS.Typography.micro.weight(.medium))
            }
            .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text2)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private func switchToVideo(_ video: BiliFeedVideo) {
        player.pause()
        activeBVID = video.bvid
        activeFallbackTitle = video.title
        activeFallbackAuthor = video.author
        selectedEpisode = nil
        likedState = false
        coinedState = false
        watchLaterState = false
        actionToast = nil
        comments = []
        currentTime = 0
        Task { await loadVideoAndPlay(seekTo: 0) }
    }

    private func loadVideoAndPlay(seekTo seconds: Double) async {
        loading = true
        errorMsg = nil
        let targetBV = curBVID
        async let infoTask = BiliNativeStreamClient.fetchVideoDetail(bvid: targetBV)
        async let relTask = BiliNativeStreamClient.fetchRelatedVideos(bvid: targetBV)
        let (info, rels) = await (infoTask, relTask)
        detail = info
        relatedVideos = rels
        guard let ep = selectedEpisode ?? info?.pages.first else {
            loading = false
            errorMsg = "无法获取该视频信息，请尝试重试或使用内置网页播放。"
            return
        }
        selectedEpisode = ep
        if let aid = info?.aid, aid > 0 {
            Task { await loadComments(aid: aid) }
        }
        await startEpisodePlayback(cid: ep.cid, qn: currentQN, seekTo: seconds)
    }

    private func switchEpisode(_ ep: BiliPageEpisode) async {
        loading = true
        errorMsg = nil
        await startEpisodePlayback(cid: ep.cid, qn: currentQN, seekTo: 0)
    }

    private func switchStreamQuality(qn: Int, seekTo seconds: Double) async {
        guard let cid = selectedEpisode?.cid else { return }
        loading = true
        await startEpisodePlayback(cid: cid, qn: qn, seekTo: seconds)
    }

    private func startEpisodePlayback(cid: Int, qn: Int, seekTo seconds: Double) async {
        let targetBV = curBVID
        let cookie = biliAuth.cookieHeader
        async let streamTask = BiliNativeStreamClient.fetchPlayStream(bvid: targetBV, cid: cid, qn: qn, cookie: cookie)
        async let dmTask = BiliNativeStreamClient.fetchDanmaku(cid: cid)
        let (streamRes, dms) = await (streamTask, dmTask)
        danmakuList = dms

        guard let streamRes else {
            loading = false
            errorMsg = "该视频可能需要登录/版权受限，暂无法直接解析免登流，可点下方使用内置网页播放。"
            return
        }

        currentQN = streamRes.actualQN
        qualities = streamRes.qualities

        var headers = [
            "Referer": "https://www.bilibili.com/video/\(bvid)",
            "User-Agent": BiliNativeStreamClient.safariUA
        ]
        if !cookie.isEmpty { headers["Cookie"] = cookie }
        activeStreamURL = streamRes.url
        activeStreamHeaders = headers
        let asset: AVURLAsset
        if let localURL = offlineCache.localFileURL(for: targetBV) {
            asset = AVURLAsset(url: localURL)
        } else {
            asset = AVURLAsset(url: streamRes.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        if seconds > 1 {
            let target = CMTime(seconds: seconds, preferredTimescale: 600)
            await player.seek(to: target)
        }
        player.play()
        player.rate = playbackRate
        isPlaying = true
        loading = false
    }

    private func togglePlay() {
        DSHaptics.tap()
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = playbackRate
            isPlaying = true
        }
    }

    private func seekBy(_ delta: Double) {
        DSHaptics.tap()
        let next = min(max(0, currentTime + delta), max(1, duration))
        currentTime = next
        let cm = CMTime(seconds: next, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "00:00" }
        let total = Int(sec)
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
