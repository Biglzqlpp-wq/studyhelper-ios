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

struct BiliVideoDetail: Sendable {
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
            return BiliVideoDetail(bvid: bvid, title: title, desc: desc, author: author, views: views, likes: likes, coins: coins, pages: eps)
        } catch {
            return nil
        }
    }

    static func fetchPlayStream(bvid: String, cid: Int, qn: Int) async -> (url: URL, actualQN: Int, qualities: [BiliQualityOption])? {
        let endpoint = "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)&qn=\(qn)&fnval=1&platform=html5&high_quality=1"
        guard let url = URL(string: endpoint) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/video/\(bvid)", forHTTPHeaderField: "Referer")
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

// MARK: - 原生实时滚动弹幕渲染层

private struct BiliDanmakuOverlay: View {
    let items: [BiliDanmakuItem]
    let currentTime: Double
    let isPlaying: Bool
    let enabled: Bool

    var body: some View {
        if enabled && !items.isEmpty {
            GeometryReader { geo in
                let windowSec = 7.5
                let visible = items.filter { item in
                    let dt = currentTime - item.time
                    return dt >= 0 && dt <= windowSec
                }.prefix(24)

                ZStack(alignment: .topLeading) {
                    ForEach(Array(visible)) { item in
                        let progress = (currentTime - item.time) / windowSec
                        let xPos = geo.size.width * (1.05 - progress * 1.45)
                        let yPos = CGFloat(item.track) * 22 + 12
                        Text(item.text)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(hex: item.colorHex == 0 ? 0xFFFFFF : item.colorHex))
                            .shadow(color: .black.opacity(0.85), radius: 1.5, x: 1, y: 1)
                            .lineLimit(1)
                            .fixedSize()
                            .position(x: xPos, y: yPos)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
            .allowsHitTesting(false)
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

    private let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    private let progressTimer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if !isFullscreen {
                topBar
            }

            // 本地原生播放器视窗（支持全屏切换 + 真实弹幕 + 完整自研控件）
            playerViewport
                .frame(maxWidth: .infinity)
                .frame(height: isFullscreen ? nil : 236)
                .frame(maxHeight: isFullscreen ? .infinity : 236)
                .background(Color.black)

            if !isFullscreen {
                videoInfoScroll
            }
        }
        .background((isFullscreen ? Color.black : DS.Palette.canvas).ignoresSafeArea())
        .statusBarHidden(isFullscreen)
        .task {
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
        HStack(spacing: 10) {
            Button {
                player.pause()
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                    .frame(width: 36, height: 36)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("本地原生播放器")
                    .font(DS.Typography.tag)
                    .foregroundStyle(DS.Palette.brass)
                Text(detail?.title ?? fallbackTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            Button {
                player.pause()
                showWebFallback = true
            } label: {
                Text("网页兜底")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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

            // 真实滚动弹幕层
            BiliDanmakuOverlay(items: danmakuList, currentTime: currentTime, isPlaying: isPlaying, enabled: danmakuEnabled)

            if loading {
                VStack(spacing: 8) {
                    ProgressView().tint(DS.Palette.brass)
                    Text("正在解析本地高清流与弹幕…")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(14)
                .background(Color.black.opacity(0.65))
            }

            if let errorMsg, !loading {
                VStack(spacing: 10) {
                    Text(errorMsg)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button("重试解析") {
                            Task { await loadVideoAndPlay(seekTo: currentTime) }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(DS.Palette.brass)

                        Button("使用内置网页播放") {
                            showWebFallback = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.white.opacity(0.2))
                    }
                }
                .padding(16)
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
            HStack(spacing: 8) {
                if isFullscreen {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { isFullscreen = false }
                    } label: {
                        Image(systemName: "chevron.backward")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(8)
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
                    HStack(spacing: 3) {
                        Image(systemName: danmakuEnabled ? "captions.bubble.fill" : "captions.bubble")
                        Text(danmakuEnabled ? "弹幕开" : "弹幕关")
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(danmakuEnabled ? DS.Palette.brass : .white.opacity(0.75))
                    .padding(.horizontal, 7).padding(.vertical, 4)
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
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 4)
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
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Color.black.opacity(0.55))
                    }
                }
            }
            .padding(.horizontal, 10).padding(.top, 8)
            .background(LinearGradient(colors: [Color.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom))

            Spacer()

            // 中部：快退 10s / 播放暂停 / 快进 10s
            HStack(spacing: 28) {
                Button { seekBy(-10) } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)

                Button { togglePlay() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 52, height: 52)
                        .background(DS.Palette.brass, in: Circle())
                }
                .buttonStyle(.plain)

                Button { seekBy(10) } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            // 底部进度条 + 时间 + 画面比例 + 全屏
            HStack(spacing: 8) {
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
                        .padding(5)
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    withAnimation(.easeInOut(duration: 0.22)) { isFullscreen.toggle() }
                } label: {
                    Image(systemName: isFullscreen ? "arrow.down.forward.and.arrow.up.backward" : "viewfinder")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(5)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.bottom, 8).padding(.top, 4)
            .background(LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var videoInfoScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 标题与 UP 主信息
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail?.title ?? fallbackTitle)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        HStack(spacing: 10) {
                            Label(detail?.author ?? fallbackAuthor, systemImage: "person.circle.fill")
                                .foregroundStyle(DS.Palette.brass)
                            if let d = detail {
                                Label("\(d.views)", systemImage: "play.circle")
                                Label("\(d.likes)", systemImage: "hand.thumbsup")
                            }
                            Spacer()
                            Text("弹幕 \(danmakuList.count)")
                                .foregroundStyle(DS.Palette.cold)
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DS.Palette.text3)

                        if let desc = detail?.desc, !desc.isEmpty {
                            Divider()
                            Text(desc)
                                .font(.caption)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(4)
                        }
                    }
                }

                // 多 P 分集切换
                if let pages = detail?.pages, pages.count > 1 {
                    LSSection(index: "01", title: "分集选集", trailing: "共 \(pages.count) P")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(pages) { ep in
                                let active = (selectedEpisode?.cid == ep.cid)
                                Button {
                                    DSHaptics.tap()
                                    selectedEpisode = ep
                                    Task { await switchEpisode(ep) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("P\(ep.page)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text3)
                                        Text(ep.part)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text2)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: 140, alignment: .leading)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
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
            .padding(.vertical, 14)
        }
    }

    // MARK: - 播放器控制逻辑

    private func loadVideoAndPlay(seekTo seconds: Double) async {
        loading = true
        errorMsg = nil
        let info = await BiliNativeStreamClient.fetchVideoDetail(bvid: bvid)
        detail = info
        guard let ep = selectedEpisode ?? info?.pages.first else {
            loading = false
            errorMsg = "无法获取该视频信息，请尝试重试或使用内置网页播放。"
            return
        }
        selectedEpisode = ep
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
        async let streamTask = BiliNativeStreamClient.fetchPlayStream(bvid: bvid, cid: cid, qn: qn)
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

        let headers = [
            "Referer": "https://www.bilibili.com/video/\(bvid)",
            "User-Agent": BiliNativeStreamClient.safariUA
        ]
        let asset = AVURLAsset(url: streamRes.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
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
