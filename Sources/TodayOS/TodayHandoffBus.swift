import SwiftUI
import UIKit

// MARK: - Windows ⇄ iPhone 深层双机接力 & 加密万能剪贴板协议（复用 E2EE handoff_v2）

struct HandoffPacket: E2EESyncable, Equatable {
    let id: String            // "latest_handoff" | "universal_clip" | "brain_state"
    var sourceDevice: String  // "ios" | "windows"
    var kind: String          // "book_progress" | "bili_video" | "focus_session" | "universal_clip" | "brain_state"
    var title: String
    var payload: String       // BV号 / 链接 / 剪贴板正文 / JSON 摘要
    var progress: Double      // 0...1 或秒数
    var updatedAt: String
}

@MainActor
final class TodayHandoffManager: ObservableObject {
    static let shared = TodayHandoffManager()

    @Published private(set) var incomingHandoff: HandoffPacket? = nil
    @Published private(set) var incomingClip: HandoffPacket? = nil
    @Published private(set) var peerBrainSummary: String = ""
    @Published private(set) var lastSyncNotice: String = ""

    private var space = ""
    private var cacheKey: String { "todayos.handoff.packets.v3." + space }
    private var localPackets: [HandoffPacket] = []

    private init() {}
    func activate(_ id: String) {
        guard id != space else { return }
        space = id
        localPackets = []
        incomingClip = nil
        incomingHandoff = nil
        peerBrainSummary = ""
        lastSyncNotice = ""
        if let d = UserDefaults.standard.data(forKey: cacheKey),
           let arr = try? JSONDecoder().decode([HandoffPacket].self, from: d) {
            localPackets = arr.filter { !$0.id.hasPrefix("notice.") && !$0.id.hasPrefix("memo.") }
            applyMerged(arr)
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(localPackets) {
            UserDefaults.standard.set(d, forKey: cacheKey)
        }
    }

    private func upsertLocal(_ packet: HandoffPacket) {
        localPackets.removeAll { $0.id == packet.id }
        localPackets.append(packet)
        persist()
    }

    private func applyMerged(_ packets: [HandoffPacket]) {
        localPackets = packets.filter { !$0.id.hasPrefix("habits.") && !$0.id.hasPrefix("notice.") && !$0.id.hasPrefix("memo.") }
        persist()
        if let h = packets.first(where: { $0.id == "latest_handoff" && $0.sourceDevice == "windows" && !$0.title.isEmpty }) {
            incomingHandoff = h
        }
        if let c = packets.first(where: { $0.id == "universal_clip" && $0.sourceDevice == "windows" && !$0.payload.isEmpty }) {
            incomingClip = c
        }
        if let b = packets.first(where: { $0.id == "brain_state" && $0.sourceDevice == "windows" && !$0.payload.isEmpty }) {
            peerBrainSummary = b.payload
        }
    }

    /// 推送当前阅读/观影/专注接力状态给 Windows 端
    func publishHandoff(kind: String, title: String, payload: String, progress: Double = 0, sync: SyncEngine) async {
        let iso = ISO8601DateFormatter().string(from: Date())
        let pkt = HandoffPacket(
            id: "latest_handoff",
            sourceDevice: "ios",
            kind: kind,
            title: title,
            payload: payload,
            progress: progress,
            updatedAt: iso
        )
        activate(sync.currentSpace)
        upsertLocal(pkt)
        await syncPackets(sync: sync)
    }

    /// 一键加密发送当前手机剪贴板（或指定文本）给 Windows 电脑
    func sendClipToPC(_ text: String, sync: SyncEngine) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let iso = ISO8601DateFormatter().string(from: Date())
        let pkt = HandoffPacket(
            id: "universal_clip",
            sourceDevice: "ios",
            kind: "universal_clip",
            title: String(clean.prefix(36)),
            payload: String(clean.prefix(1200)),
            progress: 0,
            updatedAt: iso
        )
        activate(sync.currentSpace)
        upsertLocal(pkt)
        await syncPackets(sync: sync)
        lastSyncNotice = "已加密发送至 Windows 电脑"
    }

    /// 将手机全维状态（心流/运动/B站双轨/CS2预约/存钱目标）同步给电脑端共享同一大脑
    func syncBrainAndPull(store: LocalStore, sync: SyncEngine) async {
        let deep = TodayDeepIntelligenceEngine.shared
        deep.recompute(store: store)
        let sports = DoSportsStore.shared
        let bili = BiliUsageTracker.shared
        let cs2 = CS2WatchBookingStore.shared.booking
        let summary = [
            "心流 \(deep.readiness.score)分(\(deep.readiness.band))",
            "今日运动 \(sports.todayMinutes)m",
            "B站 学\(bili.todayStudyMinutes)m/娱\(bili.todayLeisureMinutes)m",
            cs2.map { "预约CS2 \($0.startTimeCST) \($0.title)" } ?? ""
        ].filter { !$0.isEmpty }.joined(separator: " · ")

        let iso = ISO8601DateFormatter().string(from: Date())
        let pkt = HandoffPacket(
            id: "brain_state",
            sourceDevice: "ios",
            kind: "brain_state",
            title: "iPhone 实时状态",
            payload: summary,
            progress: Double(deep.readiness.score) / 100.0,
            updatedAt: iso
        )
        activate(sync.currentSpace)
        upsertLocal(pkt)
        await syncPackets(sync: sync)
    }

    private func syncPackets(sync: SyncEngine) async {
        let id = sync.currentSpace
        guard let client = await sync.activeClient(), id == space, space == sync.currentSpace,
              id == LocalStore.accountSpace(client.user) else { return }
        let pass = E2EEKeychain.load(user: client.user)
        guard !pass.isEmpty else { return }
        if let merged = try? await E2EEVaultClient.syncNamespace("handoff_v2", localItems: localPackets, client: client, passphrase: pass, stillCurrent: { [weak self] in
            self?.space == id && sync.currentSpace == id && !Task.isCancelled
        }) {
            guard id == space, space == sync.currentSpace else { return }
            applyMerged(merged)
        }
    }

    func dismissIncomingClip() {
        incomingClip = nil
    }

    /// 智能识别万能剪贴板类型：BV 号 / 直链 URL / 普通文本
    static func extractBvid(from text: String) -> String? {
        guard let r = text.range(of: "BV[0-9A-Za-z]{10}", options: .regularExpression) else { return nil }
        return String(text[r])
    }

    static func extractURL(from text: String) -> URL? {
        guard let r = text.range(of: "https?://[^\\s]+", options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }
}

// MARK: - 首页双机接力 & 万能剪贴板极简工业条

struct HandoffContinuityStrip: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var handoff = TodayHandoffManager.shared
    @ObservedObject private var relay = DeviceRelay.shared
    @State private var playingBvid: String? = nil
    @State private var noticeText: String = ""

    var body: some View {
        VStack(spacing: DS.Spacing.tight) {
            // 1. 来自 Windows 电脑的实时进度接力棒
            if relay.data.active && relay.data.unread > 0 {
                Button("来自电脑 · " + String(relay.data.unread),systemImage:"tray.full") { relay.presented = true }
                    .buttonStyle(.bordered)
            }
            if let h = handoff.incomingHandoff {
                Button {
                    DSHaptics.tap()
                    handleHandoffTap(h)
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        Image(systemName: "laptopcomputer.and.iphone")
                            .font(DS.Typography.small.weight(.bold))
                            .foregroundStyle(DS.Palette.success)
                        Text("从电脑继续")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
                            .background(DS.Palette.success)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                        Text(h.title)
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("继续 ›")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.success)
                    }
                    .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.sm)
                    .background(DS.Palette.success.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.success.opacity(0.38), lineWidth: 0.9))
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
                .buttonStyle(.plain)
            }

            // 2. 来自 Windows 电脑的加密万能剪贴板（自动识别 BV 号 / 链接 / 文本）
            if let clip = handoff.incomingClip {
                let bv = TodayHandoffManager.extractBvid(from: clip.payload)
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: bv != nil ? "play.rectangle.fill" : "doc.on.clipboard.fill")
                        .font(DS.Typography.small.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Text(bv != nil ? "电脑发来 B 站视频 \(bv!)" : "电脑剪贴板：\(clip.title)")
                        .font(DS.Typography.small.weight(.medium))
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        DSHaptics.tap()
                        if let bv {
                            playingBvid = bv
                        } else {
                            UIPasteboard.general.string = clip.payload
                            noticeText = "已复制到手机剪贴板"
                        }
                    } label: {
                        Text(bv != nil ? "直接播放" : "复制")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                    }
                    .buttonStyle(.plain)
                    Button {
                        handoff.dismissIncomingClip()
                    } label: {
                        Image(systemName: "xmark")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.sm)
                .background(DS.Palette.card)
                .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.brass.opacity(0.42), lineWidth: 0.9))
                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
            }

            if !noticeText.isEmpty {
                Text(noticeText)
                    .font(DS.Typography.micro)
                    .foregroundStyle(DS.Palette.success)
            }
        }
        .fullScreenCover(item: Binding(
            get: { playingBvid.map { HandoffBvidTarget(bvid: $0) } },
            set: { if $0 == nil { playingBvid = nil } }
        )) { target in
            BiliLocalPlayerView(bvid: target.bvid, fallbackTitle: "电脑接力视频 \(target.bvid)", fallbackAuthor: "电脑推送")
                .environmentObject(store)
                .studyToneColorScheme()
        }
    }

    private func handleHandoffTap(_ h: HandoffPacket) {
        if h.kind == "bili_video", let bv = TodayHandoffManager.extractBvid(from: h.payload) {
            playingBvid = bv
        } else if h.kind == "book_progress" {
            IndustrialNavState.shared.sidebarRoute = .bookshelf
        } else {
            UIPasteboard.general.string = h.payload
            noticeText = "已接力：\(h.title)"
        }
    }
}

private struct HandoffBvidTarget: Identifiable {
    let id = UUID()
    let bvid: String
}
