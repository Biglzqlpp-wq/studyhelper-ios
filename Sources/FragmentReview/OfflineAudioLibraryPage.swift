import SwiftUI

// MARK: - 3 随身离线音频库（页面）
//
// 四类音轨共用一个播放器：后台播放、单句循环、睡眠定时。
// 只读本机缓存与随包资源；联网时把服务端 TTS 补进缓存。

struct OfflineAudioLibraryPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var library = OfflineAudioLibrary.shared
    @StateObject private var player = OfflineAudioPlayer.shared

    @State private var category: OfflineAudioCategory = .listening

    private var visible: [OfflineAudioTrack] {
        library.tracks.filter { $0.category == category }
    }

    private var cachedTotal: Int {
        library.tracks.filter { library.cachedIDs.contains($0.id) }.count
    }

    var body: some View {
        LSPage(no: "FR-03", en: "OFFLINE AUDIO",
               title: "随身离线音频",
               subtitle: "听力、拼读、文言文朗读和你的复述，装进一个播放器。",
               sideTop: "\(cachedTotal)/\(library.tracks.count) 已缓存",
               sideBottom: player.sleepText ?? "后台播放") {

            overviewCard
            categoryRow
            if player.track != nil {
                playerCard
            }
            listCard

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("怎么用")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("先在 Wi-Fi 下点「缓存本类」，服务端生成的音频会落到本机；之后飞行模式也能听。录音文件来自口语日记、古诗文跟读与三分钟小老师，删除对应页面录音后会从这里消失。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear {
            Task { @MainActor in
                await library.prepare(sync: sync)
            }
        }
    }

    // MARK: - 概览

    private var overviewCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "LIBRARY / 离线库",
                             tag: library.syncing ? "SYNCING" : "\(cachedTotal) 已缓存")
                HStack(spacing: DS.Spacing.sm) {
                    ForEach(OfflineAudioCategory.allCases) { item in
                        let count = library.counts(item)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("\(count.cached)/\(count.total)")
                                .font(DS.Typography.caption.monospaced().weight(.bold))
                                .foregroundStyle(item == category ? DS.Palette.accent : DS.Palette.text2)
                            Text(item.rawValue)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        Task { @MainActor in
                            await library.cacheCategory(category)
                        }
                    } label: {
                        HStack(spacing: DS.Spacing.tight) {
                            if library.syncing { ProgressView().scaleEffect(0.65).tint(.white) }
                            Text(library.syncing ? "缓存中…" : "缓存本类")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(library.syncing)

                    Button {
                        library.reload()
                    } label: {
                        Text("刷新").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(library.syncing)
                }

                if let message = library.syncMessage {
                    Text(message)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                if let error = library.lastError {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(OfflineAudioCategory.allCases) { item in
                    let active = item == category
                    let count = library.counts(item)
                    Button {
                        category = item
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: item.icon)
                                .font(DS.Typography.micro.weight(.semibold))
                            Text("\(item.rawValue) \(count.total)")
                                .font(DS.Typography.micro.weight(.medium))
                        }
                        .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.tight)
                        .background {
                            Rectangle().fill(active ? DS.Palette.accentSoft : DS.Palette.card3)
                        }
                        .overlay {
                            Rectangle().stroke(active ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                               lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 播放器

    private var playerCard: some View {
        DSCard {
            if let track = player.track {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.tight) {
                        Chip(text: track.category.rawValue, tint: DS.Palette.accent)
                        Spacer()
                        if let sleep = player.sleepText {
                            Text("睡眠 \(sleep)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.warning)
                        }
                        Text(player.loop ? "LOOP 1" : "LIST")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }

                    Text(track.title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                    Text(track.subtitle)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(2)

                    HStack(spacing: DS.Spacing.sm) {
                        iconButton("backward.end.fill") { player.previous() }
                        Button {
                            if player.playing {
                                player.pause()
                            } else if player.paused {
                                player.resume()
                            } else {
                                play(track)
                            }
                        } label: {
                            Image(systemName: player.playing ? "pause.fill" : "play.fill")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.control)
                                .background(DS.Palette.accent)
                        }
                        .buttonStyle(.plain)
                        iconButton("forward.end.fill") { player.next() }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            player.toggleLoop()
                        } label: {
                            Text(player.loopText).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Menu {
                            Button("关闭定时") { player.cancelSleepTimer() }
                            Button("15 分钟后暂停") { player.setSleep(minutes: 15) }
                            Button("30 分钟后暂停") { player.setSleep(minutes: 30) }
                            Button("45 分钟后暂停") { player.setSleep(minutes: 45) }
                        } label: {
                            Text(player.sleepText == nil ? "睡眠定时" : "睡眠 \(player.sleepText ?? "")")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, DS.Layout.gutter)
                                .padding(.vertical, DS.Spacing.control)
                                .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(Color.clear) }
                                .overlay {
                                    CutCornerShape(cut: DS.Radius.cutSmall)
                                        .stroke(DS.Palette.hairline, lineWidth: 1)
                                }
                        }
                    }

                    if let failure = player.failure {
                        Text(failure)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
            }
        }
    }

    private func iconButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(DS.Typography.caption.weight(.semibold))
                .foregroundStyle(DS.Palette.text2)
                .frame(width: 42, height: 38)
                .studyPanel(DS.Palette.card3)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表

    private var listCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "02", title: "音频列表", trailing: "\(visible.count)")
            if visible.isEmpty {
                EmptyStateView(icon: category.icon,
                               title: "这一类还没有音频",
                               message: emptyMessage)
            } else {
                DSCard(padding: DS.Spacing.md) {
                    VStack(spacing: 0) {
                        ForEach(visible.prefix(120)) { track in
                            trackRow(track)
                        }
                    }
                }
                if visible.count > 120 {
                    Text("共 \(visible.count) 条，先显示前 120 条；缩小类别可以看全。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    private var emptyMessage: String {
        switch category {
        case .record:
            return "先去「口语日记 / 古诗文遮句 / 三分钟小老师」录一段，录音会自动出现在这里。"
        case .listening:
            return "随包精听素材缺失时，连上电脑端服务同步一次再回来。"
        default:
            return "随包词库或篇库为空；先同步内容热更新。"
        }
    }

    private func trackRow(_ track: OfflineAudioTrack) -> some View {
        let active = player.track?.id == track.id
        let cached = library.isCached(track)
        return HStack(spacing: DS.Spacing.sm) {
            Button {
                play(track)
            } label: {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: active && player.playing ? "pause.circle.fill" : "play.circle")
                        .font(DS.Typography.reading.weight(.regular))
                        .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text3)
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(track.title)
                            .font(DS.Typography.body)
                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text2)
                            .lineLimit(1)
                        Text(track.subtitle)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !cached {
                Button {
                    Task { @MainActor in
                        _ = await library.cache(track)
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                }
                .buttonStyle(.plain)
            } else {
                Text("已缓存")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.success)
            }
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func play(_ track: OfflineAudioTrack) {
        let queue = Array(visible)
        let start = queue.firstIndex { $0.id == track.id } ?? 0
        player.play(queue: queue, startAt: start)
    }
}