import Foundation
import SwiftUI

/// TodayOS — Emotion & Cognitive Growth System（iOS 端 Life Center 模块）
/// 仅对 fxerly 账号开放；所有请求通过请求头传递凭证，禁用重定向，严禁将凭证放入 URL。
struct EmotionEventDTO: Codable, Identifiable {
    let id: String
    let schemaVersion: Int
    let userId: String
    let occurredAt: String
    let createdAt: String
    let updatedAt: String
    let timezone: String
    let sourceDevice: String
    let emotions: [String]
    let intensity: Int?
    let triggers: [String]
    let selfBlame: String?
    let reactions: [String]
    let note: String?
    let automaticThought: String?
    let alternativeThought: String?
    let needs: [String]
    let copingActions: [String]
    let followUpIntensity: Int?
    let followUpAt: String?
    let syncStatus: String
}

struct EmotionListResponse: Codable {
    let ok: Bool
    let count: Int?
    let items: [EmotionEventDTO]?
    let error: String?
}

struct EmotionWriteResponse: Codable {
    let ok: Bool
    let error: String?
}

private final class EmotionNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

@MainActor
final class EmotionCenterStore: ObservableObject {
    @Published var events: [EmotionEventDTO] = []
    @Published var statusMessage: String = ""
    @Published var isLoading: Bool = false

    private let redirectDelegate = EmotionNoRedirectDelegate()
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg, delegate: redirectDelegate, delegateQueue: nil)
    }()

    static func isOwnerAccount(_ user: String) -> Bool {
        user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "fxerly"
    }

    func reset() {
        events = []
        statusMessage = ""
        isLoading = false
    }

    func loadEvents(serverBase: String, user: String, token: String) async {
        let cleanUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isOwnerAccount(cleanUser) else {
            reset()
            statusMessage = "情绪与认知成长中心仅对专属账号 fxerly 开放。"
            return
        }
        guard !serverBase.isEmpty, !token.isEmpty else {
            events = []
            statusMessage = "请先在账号设置中配置服务端地址与登录态。"
            return
        }
        guard let url = URL(string: serverBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v3/emotion/events?limit=100") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(cleanUser, forHTTPHeaderField: "X-Study-User")
        req.setValue(token, forHTTPHeaderField: "X-Study-Token")
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403) {
                events = []
                statusMessage = "身份校验未通过（HTTP \(http.statusCode)），请重新登录专属账号。"
                return
            }
            let decoded = try JSONDecoder().decode(EmotionListResponse.self, from: data)
            if decoded.ok {
                events = decoded.items ?? []
                statusMessage = "已加载 \(events.count) 条情绪记录"
            } else {
                statusMessage = decoded.error ?? "加载失败"
            }
        } catch {
            statusMessage = "连接服务端失败（离线数据不会丢弃，稍后可重试）"
        }
    }

    func quickSubmit(serverBase: String, user: String, token: String, emotions: [String], intensity: Int?, note: String?) async -> Bool {
        let cleanUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isOwnerAccount(cleanUser) else {
            statusMessage = "情绪与认知成长中心仅对专属账号 fxerly 开放。"
            return false
        }
        guard !serverBase.isEmpty, !token.isEmpty else {
            statusMessage = "请先在账号设置中配置服务端地址与登录态。"
            return false
        }
        guard let url = URL(string: serverBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v3/emotion/events") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(cleanUser, forHTTPHeaderField: "X-Study-User")
        req.setValue(token, forHTTPHeaderField: "X-Study-Token")
        let payload: [String: Any?] = [
            "clientMutationId": "ios_\(UUID().uuidString.prefix(12))",
            "occurredAt": ISO8601DateFormatter().string(from: Date()),
            "timezone": TimeZone.current.identifier,
            "sourceDevice": "ios-todayos",
            "emotions": emotions,
            "intensity": intensity,
            "note": (note?.isEmpty == false) ? note : nil
        ]
        let cleanPayload = payload.compactMapValues { $0 }
        req.httpBody = try? JSONSerialization.data(withJSONObject: cleanPayload)
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let err = (try? JSONDecoder().decode(EmotionWriteResponse.self, from: data))?.error
                statusMessage = err ?? "保存失败（HTTP \(http.statusCode)），草稿已保留"
                return false
            }
            if let decoded = try? JSONDecoder().decode(EmotionWriteResponse.self, from: data), !decoded.ok {
                statusMessage = decoded.error ?? "保存失败，草稿已保留"
                return false
            }
            await loadEvents(serverBase: serverBase, user: cleanUser, token: token)
            return true
        } catch {
            statusMessage = "提交失败，草稿已保留，请检查网络连接"
            return false
        }
    }
}

struct EmotionCenterView: View {
    @StateObject private var store = EmotionCenterStore()
    @State private var selectedEmotions: Set<String> = []
    @State private var selectedIntensity: Int? = nil
    @State private var noteText: String = ""

    let serverBase: String
    let user: String
    let token: String

    private let presets = ["平静", "开心", "疲惫", "焦虑", "紧张", "委屈", "难过", "烦躁", "自责", "无力", "压抑", "迷茫"]

    private var isAuthorizedUser: Bool {
        EmotionCenterStore.isOwnerAccount(user)
    }

    var body: some View {
        LSPage(no: "LC", en: "LIFE CENTER", title: "情绪与认知成长中心",
               subtitle: "所有字段均非必填；私人记录默认与学习数据隔离。",
               sideTop: isAuthorizedUser ? "PRIVATE" : "LOCKED",
               sideBottom: "LIFE") {
            if !isAuthorizedUser {
                DSCard {
                    VStack(alignment: .leading, spacing: 8) {
                        LSCardHeader(kicker: "ACCESS / 专属限制", tag: "DENIED")
                        Text("情绪与认知成长中心仅对专属账号 fxerly 开放，当前账号不会读取或写入任何私人记录。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                }
            } else {
                inputCard
                if !store.statusMessage.isEmpty {
                    Text(store.statusMessage)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                }
                LSSection(index: "01", title: "最近记录", trailing: "\(store.events.count) 条")
                historyCard
            }
        }
        .task(id: user) {
            store.reset()
            selectedEmotions.removeAll()
            selectedIntensity = nil
            noteText = ""
            if isAuthorizedUser {
                await store.loadEvents(serverBase: serverBase, user: user, token: token)
            }
        }
    }

    private var inputCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "CHECK-IN / 温和记录", tag: "可选")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 8) {
                    ForEach(presets, id: \.self) { emo in
                        let on = selectedEmotions.contains(emo)
                        Button {
                            if on { selectedEmotions.remove(emo) }
                            else { selectedEmotions.insert(emo) }
                        } label: {
                            Text(emo)
                                .font(DS.Typography.small.weight(on ? .semibold : .regular))
                                .foregroundStyle(on ? DS.Palette.text1 : DS.Palette.text3)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(on ? DS.Palette.accentSoft : DS.Palette.card3)
                                .overlay(Rectangle().stroke(on ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text("情绪强度（可选）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Picker("强度", selection: Binding(
                        get: { selectedIntensity ?? 0 },
                        set: { selectedIntensity = ($0 == 0 ? nil : $0) }
                    )) {
                        Text("未选择").tag(0)
                        ForEach(1...10, id: \.self) { n in
                            Text("\(n) / 10").tag(n)
                        }
                    }
                    .pickerStyle(.menu)
                }

                TextField("可选备注（可留空）", text: $noteText, axis: .vertical)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .padding(10)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                Button {
                    Task {
                        let ok = await store.quickSubmit(
                            serverBase: serverBase,
                            user: user,
                            token: token,
                            emotions: Array(selectedEmotions),
                            intensity: selectedIntensity,
                            note: noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        if ok {
                            selectedEmotions.removeAll()
                            selectedIntensity = nil
                            noteText = ""
                        }
                    }
                } label: {
                    Text("保存记录").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(selectedEmotions.isEmpty && selectedIntensity == nil && noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var historyCard: some View {
        DSCard(padding: 12) {
            if store.events.isEmpty {
                Text(store.isLoading ? "正在加载…" : "暂无情绪记录。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.events) { ev in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(ev.emotions.joined(separator: " · "))
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Spacer()
                                if let intensity = ev.intensity {
                                    Text("强度 \(intensity)/10")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.brass)
                                }
                            }
                            if let note = ev.note, !note.isEmpty {
                                Text(note)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                            }
                            Text("\(ev.occurredAt.prefix(16)) · \(ev.sourceDevice)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }
        }
    }
}
