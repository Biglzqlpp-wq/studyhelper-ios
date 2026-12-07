import Darwin
import Foundation
import UIKit

// MARK: - Today OS 3.0 Node Core 统一协议客户端与双机互联引擎

enum NodeCoreStatus: Equatable {
    case unknown
    case nodeV3Online(version: String, address: String)
    case legacyPS1(address: String)
    case offline

    var badgeText: String {
        switch self {
        case .unknown: return "探测中"
        case .nodeV3Online(let v, _): return "NODE 3.0 · \(v)"
        case .legacyPS1: return "PS1 兼容模式"
        case .offline: return "本机离线模式"
        }
    }

    var isNodeV3: Bool {
        if case .nodeV3Online = self { return true }
        return false
    }
}

struct WirelessScanPendingItem: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let subject: String
    let createdAt: String
    let imageFilenames: [String]
    var pushed: Bool
}

@MainActor
final class TodayOSCoreMonitor: ObservableObject {
    static let shared = TodayOSCoreMonitor()

    @Published private(set) var status: NodeCoreStatus = .unknown
    @Published private(set) var isDiscoveringLan = false
    @Published private(set) var discoverStatusText: String = ""
    @Published private(set) var pendingWirelessScans: [WirelessScanPendingItem] = []

    private let queueKey = "todayos.wireless.scan.queue.v1"

    private init() {
        loadWirelessQueue()
    }

    /// 探测当前活动通道是否跑着电脑端 Node 绞杀者核心（/api/v3/core/status）。
    func refreshCoreStatus(sync: SyncEngine) async {
        guard let client = await sync.activeClient() else {
            status = .offline
            return
        }
        let addr = sync.activeAddress
        if let raw = try? await client.getData(path: "api/v3/core/status"),
           let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           (obj["ok"] as? Bool) == true {
            let ver = (obj["version"] as? String) ?? "v3"
            status = .nodeV3Online(version: ver, address: addr)
            await flushWirelessScanQueue(sync: sync)
            return
        }
        if await client.ping(timeout: 2.5) {
            status = .legacyPS1(address: addr)
        } else {
            status = .offline
        }
    }

    // MARK: - 通用 v3 GET / POST 封装（短超时，失败返 nil 交由调用方无感离线降级）

    static func getJSON(path: String,
                        query: [URLQueryItem] = [],
                        sync: SyncEngine) async -> [String: Any]? {
        guard let client = await sync.activeClient(),
              let raw = try? await client.getData(path: path, query: query),
              let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            return nil
        }
        return obj
    }

    static func postJSON(path: String,
                         body: [String: Any],
                         sync: SyncEngine,
                         timeout: TimeInterval = 6) async -> [String: Any]? {
        guard let client = await sync.activeClient(),
              let raw = try? await client.postData(path: path, body: body, timeout: timeout),
              let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            return nil
        }
        return obj
    }

    // MARK: - #24 局域网 3 秒并发寻机（告别 DHCP 换 IP 手抄地址）

    @discardableResult
    func discoverLanCore(sync: SyncEngine) async -> String? {
        guard !isDiscoveringLan else { return nil }
        isDiscoveringLan = true
        discoverStatusText = "正在读取当前局域网段…"
        defer { isDiscoveringLan = false }

        guard let localIP = Self.currentWiFiIPv4() else {
            discoverStatusText = "未检测到局域网 Wi-Fi IP，请确认手机与电脑在同一 Wi-Fi，或直接扫码连接。"
            return nil
        }

        let parts = localIP.split(separator: ".")
        guard parts.count == 4 else {
            discoverStatusText = "本机地址异常（\(localIP)），请使用扫码连接。"
            return nil
        }
        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
        let myHost = Int(parts[3]) ?? -1
        discoverStatusText = "正在并行扫描 \(prefix).* :8000 …"

        // 优先把历史候选的同网段地址放最前面，其余 1...254 分批并发探测（总耗时 <= 3.5 秒）
        var hosts: [Int] = []
        for cand in sync.candidates {
            if let u = URL(string: cand), let h = u.host, h.hasPrefix(prefix + "."),
               let last = Int(h.split(separator: ".").last ?? ""), last != myHost, !hosts.contains(last) {
                hosts.append(last)
            }
        }
        for n in 1...254 where n != myHost && !hosts.contains(n) {
            hosts.append(n)
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 0.85
        config.timeoutIntervalForResource = 1.2
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var foundAddress: String?
        let batchSize = 36
        var offset = 0
        while offset < hosts.count && foundAddress == nil {
            let end = min(offset + batchSize, hosts.count)
            let batch = Array(hosts[offset..<end])
            offset = end

            foundAddress = await withTaskGroup(of: String?.self) { group in
                for host in batch {
                    let candidate = "http://\(prefix).\(host):8000"
                    group.addTask {
                        guard let url = URL(string: "\(candidate)/api/v3/core/status") else { return nil }
                        var req = URLRequest(url: url)
                        req.timeoutInterval = 0.85
                        if let (data, resp) = try? await session.data(for: req),
                           let http = resp as? HTTPURLResponse,
                           (200..<300).contains(http.statusCode),
                           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                           (obj["ok"] as? Bool) == true {
                            return candidate
                        }
                        // 兼容仅跑 PS1 的电脑端
                        if let pingURL = URL(string: "\(candidate)/api/ping"),
                           let (_, resp2) = try? await session.data(from: pingURL),
                           let http2 = resp2 as? HTTPURLResponse,
                           (200..<300).contains(http2.statusCode) {
                            return candidate
                        }
                        return nil
                    }
                }
                for await hit in group {
                    if let hit {
                        group.cancelAll()
                        return hit
                    }
                }
                return nil
            }
        }

        if let found = foundAddress {
            _ = sync.addCandidate(found)
            sync.promoteCandidate(found)
            await sync.applySettingsAndSync()
            await refreshCoreStatus(sync: sync)
            discoverStatusText = "已自动找到家里电脑：\(found)"
            GlobalToastCenter.shared.show("已连接电脑端：\(found)")
            return found
        } else {
            discoverStatusText = "未在 \(prefix).* 发现 8000 端口服务，请先确认电脑端 FocusLock 服务器已启动，或扫码连接。"
            return nil
        }
    }

    private static func currentWiFiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: current.pointee.ifa_name)
                    if name == "en0" { return ip }
                    if fallback == nil && (ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.hasPrefix("172.")) {
                        fallback = ip
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }

    // MARK: - #9 手机无线高拍仪直传电脑（在线直推 Node Core，离线暂存本地自动补发）

    func pushWirelessScan(images: [UIImage],
                          title: String,
                          subject: String,
                          note: String = "",
                          sync: SyncEngine) async -> Bool {
        guard !images.isEmpty else { return false }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "手机无线高拍 · \(subject)"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)

        let dir = Self.wirelessScanDirectory()
        var savedNames: [String] = []
        var previewBase64List: [String] = []
        let stamp = Int(Date().timeIntervalSince1970)
        for (idx, img) in images.enumerated() {
            let resized = Self.downscaleForTransfer(img, maxEdge: 1600)
            guard let jpeg = resized.jpegData(compressionQuality: 0.78) else { continue }
            let fname = "scan-\(stamp)-\(idx).jpg"
            let url = dir.appendingPathComponent(fname)
            try? jpeg.write(to: url, options: .atomic)
            savedNames.append(fname)
            if idx < 3 {
                previewBase64List.append("data:image/jpeg;base64," + jpeg.base64EncodedString())
            }
        }
        guard !savedNames.isEmpty else { return false }

        let item = WirelessScanPendingItem(
            id: UUID().uuidString.lowercased(),
            title: cleanTitle,
            subject: subject,
            createdAt: LearningEventV1.isoTimestamp(),
            imageFilenames: savedNames,
            pushed: false
        )

        let ok = await sendWirelessScanToCore(item: item, note: note, inlinePreviews: previewBase64List, sync: sync)
        var stored = item
        stored.pushed = ok
        pendingWirelessScans.insert(stored, at: 0)
        if pendingWirelessScans.count > 40 {
            pendingWirelessScans = Array(pendingWirelessScans.prefix(40))
        }
        saveWirelessQueue()
        return ok
    }

    func flushWirelessScanQueue(sync: SyncEngine) async {
        var changed = false
        let dir = Self.wirelessScanDirectory()
        for idx in pendingWirelessScans.indices where !pendingWirelessScans[idx].pushed {
            let item = pendingWirelessScans[idx]
            var previews: [String] = []
            for fname in item.imageFilenames.prefix(2) {
                if let d = try? Data(contentsOf: dir.appendingPathComponent(fname)) {
                    previews.append("data:image/jpeg;base64," + d.base64EncodedString())
                }
            }
            if await sendWirelessScanToCore(item: item, note: "离线补发高拍件", inlinePreviews: previews, sync: sync) {
                pendingWirelessScans[idx].pushed = true
                changed = true
            }
        }
        if changed { saveWirelessQueue() }
    }

    private func sendWirelessScanToCore(item: WirelessScanPendingItem,
                                        note: String,
                                        inlinePreviews: [String],
                                        sync: SyncEngine) async -> Bool {
        let summaryText = "[\(item.subject) 无线高拍 \(item.imageFilenames.count) 页] \(item.title)" + (note.isEmpty ? "" : "｜\(note)")
        let inboxBody: [String: Any] = [
            "text": summaryText,
            "source": "ios_wireless_scanner",
            "subject": item.subject,
            "meta": [
                "scanId": item.id,
                "pageCount": item.imageFilenames.count,
                "hasImages": !inlinePreviews.isEmpty
            ]
        ]
        guard let res = await Self.postJSON(path: "api/v3/inbox/add", body: inboxBody, sync: sync, timeout: 10),
              (res["ok"] as? Bool) == true else {
            return false
        }
        // 同步向异步任务队列投递一份轻量解析记录，让电脑端「服务器与解析中心」与「闪电收件箱」同时可见
        let jobBody: [String: Any] = [
            "kind": "ios_wireless_scan",
            "title": item.title,
            "subject": item.subject,
            "pageCount": item.imageFilenames.count,
            "scanId": item.id,
            "previewCount": inlinePreviews.count
        ]
        _ = await Self.postJSON(path: "api/v3/jobs/enqueue", body: jobBody, sync: sync, timeout: 6)
        return true
    }

    private static func wirelessScanDirectory() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("WirelessScans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func downscaleForTransfer(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return image }
        let ratio = maxEdge / longest
        let target = CGSize(width: floor(size.width * ratio), height: floor(size.height * ratio))
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private func loadWirelessQueue() {
        guard let data = UserDefaults.standard.data(forKey: queueKey),
              let list = try? JSONDecoder().decode([WirelessScanPendingItem].self, from: data) else {
            return
        }
        pendingWirelessScans = list
    }

    private func saveWirelessQueue() {
        if let data = try? JSONEncoder().encode(pendingWirelessScans) {
            UserDefaults.standard.set(data, forKey: queueKey)
        }
    }
}
