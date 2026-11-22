import Foundation

enum APIError: LocalizedError {
    case badURL
    case unauthorized
    case forbidden
    case http(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .badURL: return "同步地址格式不正确"
        case .unauthorized: return "凭据无效，请检查设置里的 token"
        case .forbidden: return "服务端拒绝访问（检查跨站配置）"
        case .http(let code): return "服务端返回 HTTP \(code)"
        case .badPayload: return "响应格式不兼容"
        }
    }
}

/// 探测失败的可读分类。
/// 目的：把笼统的「离线」拆成 ATS 拦截 / 本地网络权限被拒 / 连不上 / 超时，
/// 让用户一眼知道该改哪一处，而不是反复重试。
enum ProbeFailure: Equatable {
    case invalidURL
    case atsBlocked
    case localPermissionDenied
    case cannotConnect
    case noNetwork
    case timedOut
    case tls
    case http(Int)
    case other(String)

    var title: String {
        switch self {
        case .invalidURL: return "地址格式不对"
        case .atsBlocked: return "被 ATS 拦截"
        case .localPermissionDenied: return "本地网络权限被拒"
        case .cannotConnect: return "连不上服务"
        case .noNetwork: return "手机没有联网"
        case .timedOut: return "连接超时"
        case .tls: return "HTTPS 证书校验失败"
        case .http(let code): return "服务返回 HTTP \(code)"
        case .other(let text): return "网络错误：\(text)"
        }
    }

    var advice: String {
        switch self {
        case .invalidURL:
            return "填完整的 http://IP:8000，或只填 IP:8000。"
        case .atsBlocked:
            return "App 的 ATS 配置不允许明文 HTTP。本版已放开局域网明文；若仍出现，把地址改成 https 再试。"
        case .localPermissionDenied:
            return "到 iPhone 设置 → 隐私与安全性 → 本地网络，把「学习助手」打开。"
        case .cannotConnect:
            return "确认电脑上的 8000 服务已启动、手机和电脑同一 Wi-Fi、防火墙放行 8000，IP 填电脑的局域网地址。"
        case .noNetwork:
            return "检查 Wi-Fi 或蜂窝网络是否可用。"
        case .timedOut:
            return "检查 IP 是否正确、电脑是否休眠、防火墙是否拦截 8000。"
        case .tls:
            return "公网证书可能过期或不匹配（fxerly.asia 证书约每 80 天要更新一次）。"
        case .http(let code):
            if code == 401 || code == 403 {
                return "token 不一致：把设置里的 token 填到电脑端配置，或重新生成后两端同步。"
            }
            return "服务端自身报错，去看电脑端日志。"
        case .other:
            return "把这条错误原文发出来再判断。"
        }
    }
}

struct ProbeResult: Equatable {
    let ok: Bool
    let failure: ProbeFailure?
    let latencyMs: Int

    var message: String {
        guard let failure else { return "可达 · \(latencyMs) ms" }
        return failure.title
    }

    static func success(_ latencyMs: Int) -> ProbeResult {
        ProbeResult(ok: true, failure: nil, latencyMs: latencyMs)
    }

    static func failed(_ failure: ProbeFailure, _ latencyMs: Int) -> ProbeResult {
        ProbeResult(ok: false, failure: failure, latencyMs: latencyMs)
    }
}

/// 与 Windows 主站 `/api/*` 的薄客户端。
/// 只做传输与状态映射，不含通道选择与重试策略（那部分在 SyncEngine）。
struct APIClient {
    let baseURL: URL
    let user: String
    let token: String?
    /// 探测路径可配置：默认 `api/ping`（服务端免鉴权）。
    var probePath: String = "api/ping"
    var session: URLSession = .shared

    // MARK: - 接口

    /// 探测存活：不要求 token，避免「token 没配好」被误判成不在家。
    func ping(timeout: TimeInterval = 3) async -> Bool {
        await probe(timeout: timeout).ok
    }

    /// 带原因探测。超时给 3 秒：局域网正常在 100ms 内，3 秒足够，
    /// 又不会像 1.5 秒那样在电脑刚唤醒时误判成离线。
    func probe(timeout: TimeInterval = 3) async -> ProbeResult {
        let started = Date()
        guard let request = try? makeRequest(path: probePath, timeout: timeout) else {
            return .failed(.invalidURL, 0)
        }
        do {
            let (_, response) = try await session.data(for: request)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return .failed(.other("不是 HTTP 响应"), ms)
            }
            return http.statusCode == 200 ? .success(ms) : .failed(.http(http.statusCode), ms)
        } catch {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            return .failed(Self.classify(error as NSError), ms)
        }
    }

    func meta() async throws -> RemoteMeta {
        let data = try await get(path: "api/meta")
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rev = Self.intValue(object["rev"]) else {
            throw APIError.badPayload
        }
        return RemoteMeta(rev: rev,
                          updatedBy: object["updatedBy"] as? String,
                          updatedAt: object["updatedAt"] as? String)
    }

    func load() async throws -> Data {
        try await get(path: "api/load")
    }

    /// `baseRev` 不匹配时服务端返回 `{ok:false, rev}`，这里原样交给上层，不重试、不覆盖。
    func save(data: Data, baseRev: Int, clientName: String = "ios") async throws -> SaveResult {
        let request = try makeRequest(
            path: "api/save",
            method: "POST",
            query: [URLQueryItem(name: "baseRev", value: String(baseRev)),
                    URLQueryItem(name: "client", value: clientName)],
            body: data,
            contentType: "application/json; charset=utf-8"
        )
        let (payload, _) = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let ok = object["ok"] as? Bool,
              let rev = Self.intValue(object["rev"]) else {
            throw APIError.badPayload
        }
        return SaveResult(ok: ok, rev: rev)
    }

    /// 睡眠是独立接口（不并入 Fxerly.json）。
    func pushSleep(date: String, hours: Double) async throws {
        let request = try makeRequest(
            path: "api/sleep",
            method: "POST",
            query: [URLQueryItem(name: "date", value: date),
                    URLQueryItem(name: "hours", value: String(format: "%.1f", hours))]
        )
        _ = try await send(request)
    }

    // MARK: - 传输

    private func get(path: String) async throws -> Data {
        let request = try makeRequest(path: path)
        let (data, _) = try await send(request)
        return data
    }

    private func makeRequest(path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             timeout: TimeInterval = 20) throws -> URLRequest {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        // 容忍用户把探测路径写成 "/api/ping"。
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: base + "/" + cleanPath) else {
            throw APIError.badURL
        }
        components.queryItems = query + [URLQueryItem(name: "user", value: user)]
        guard let url = components.url else { throw APIError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ios/1.0.0", forHTTPHeaderField: "X-Fxly-Client")
        if let token, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Fxly-Token")
        }
        if let body {
            request.httpBody = body
            request.setValue(contentType ?? "application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badPayload }
        switch http.statusCode {
        case 200..<300:
            return (data, http)
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        default:
            throw APIError.http(http.statusCode)
        }
    }

    // MARK: - 错误归类

    /// 把 URLSession 的错误翻译成可操作的分类。
    static func classify(_ error: NSError) -> ProbeFailure {
        if error.domain == NSURLErrorDomain {
            switch error.code {
            case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                return .atsBlocked
            case NSURLErrorTimedOut:
                return .timedOut
            case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
                return .noNetwork
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return .cannotConnect
            case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                // 本地网络权限被拒时，系统常在底层塞一个 POSIX EPERM(1) / EACCES(13)。
                if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
                   underlying.domain == NSPOSIXErrorDomain,
                   underlying.code == 1 || underlying.code == 13 {
                    return .localPermissionDenied
                }
                return .cannotConnect
            case NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid,
                 NSURLErrorClientCertificateRejected,
                 NSURLErrorClientCertificateRequired:
                return .tls
            case NSURLErrorCancelled:
                return .other("请求被取消")
            default:
                return .other("NSURLError \(error.code)")
            }
        }
        if error.domain == NSPOSIXErrorDomain && (error.code == 1 || error.code == 13) {
            return .localPermissionDenied
        }
        return .other("\(error.domain) \(error.code)")
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }
}
