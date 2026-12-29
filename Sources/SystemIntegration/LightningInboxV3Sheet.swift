import SwiftUI

/// Today OS 3.0 闪电收件箱（#3 1 秒抬手入箱 + #12 免弹窗粘贴 + 三去向人工确认可撤销 + 双向同步 /api/v3/inbox/*）
struct LightningInboxV3Sheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var recorder = VoiceNoteRecorder()

    @State private var draftText: String = ""
    @State private var remoteItems: [RemoteInboxItem] = []
    @State private var syncing = false
    @State private var activeTab: Int = 0 // 0: 待分流  1: 已同步电脑

    struct RemoteInboxItem: Identifiable, Equatable {
        let id: String
        let text: String
        let source: String
        let createdAt: String
        let status: String
    }

    private var localItems: [InboxStore.Item] {
        InboxStore.items(store: store)
    }

    var body: some View {
        NavigationStack {
            LSPage(no: "INBOX", en: "LIGHTNING", title: "闪电收件箱",
                   subtitle: "1 秒语音/打字/粘贴先扔进来，晚间统一三去向确认，每次分流都可一键撤销。",
                   sideTop: "\(localItems.count) LOCAL", sideBottom: "UNDOABLE", back: false) {

                // 1. 1 秒采集卡（支持语音、打字、免弹窗 PasteButton）
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text("CAPTURE · 1 秒先记下来")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            PasteButton(payloadType: String.self) { items in
                                if let first = items.first?.trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty {
                                    draftText = first
                                }
                            }
                            .labelStyle(.iconOnly)
                            .tint(DS.Palette.brass)
                        }

                        TextEditor(text: $draftText)
                            .font(DS.Typography.body)
                            .frame(height: 84)
                            .scrollContentBackground(.hidden)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                DSHaptics.tap()
                                if recorder.isRecording {
                                    recorder.stop()
                                    if !recorder.transcript.isEmpty {
                                        draftText = draftText.isEmpty ? recorder.transcript : "\(draftText) \(recorder.transcript)"
                                    }
                                } else {
                                    Task { await recorder.start() }
                                }
                            } label: {
                                Label(recorder.isRecording ? "停止转写" : "端侧语音速记", systemImage: recorder.isRecording ? "stop.circle.fill" : "mic.fill")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: recorder.isRecording ? .primary : .ghost))

                            Button {
                                captureNow()
                            } label: {
                                Label("立刻入箱", systemImage: "bolt.fill")
                                    .font(DS.Typography.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                            .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if recorder.isRecording && !recorder.transcript.isEmpty {
                            Text("实时识别：\(recorder.transcript)")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.success)
                        }
                        if let err = recorder.errorText {
                            Text(err)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.warning)
                        }
                    }
                }

                // 2. 分流队列切换
                HStack(spacing: DS.Spacing.sm) {
                    tabChip("本机待分流 (\(localItems.count))", active: activeTab == 0) { activeTab = 0 }
                    tabChip("电脑端队列 (\(remoteItems.count))", active: activeTab == 1) {
                        activeTab = 1
                        Task { await refreshRemoteInbox() }
                    }
                }

                if activeTab == 0 {
                    if localItems.isEmpty {
                        DSCard(padding: DS.Layout.gutter) {
                            Text("收件箱已清空！随时按操作按钮、控制中心或摇一摇 1 秒记新灵感。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    } else {
                        VStack(spacing: DS.Spacing.control) {
                            ForEach(localItems) { item in
                                inboxTriageCard(item: item)
                            }
                        }
                    }
                } else {
                    if syncing {
                        ProgressView("正在同步电脑端闪电收件箱…")
                            .frame(maxWidth: .infinity)
                            .padding(DS.Spacing.airy)
                    } else if remoteItems.isEmpty {
                        DSCard(padding: DS.Layout.gutter) {
                            Text("电脑端暂无待处理项（或电脑当前离线，本机记录联网后自动同步）。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    } else {
                        VStack(spacing: DS.Spacing.control) {
                            ForEach(remoteItems) { item in
                                remoteInboxCard(item: item)
                            }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        recorder.stop()
                        dismiss()
                    }
                    .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .studyToneColorScheme()
        .task {
            await refreshRemoteInbox()
        }
        .onDisappear {
            recorder.stop()
        }
    }

    private func tabChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(DS.Typography.caption.weight(active ? .bold : .medium))
            .foregroundStyle(active ? Color.black : DS.Palette.text2)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(active ? DS.Palette.brass : DS.Palette.card)
            .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
    }

    private func inboxTriageCard(item: InboxStore.Item) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text(item.source.uppercased())
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Text(item.at)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
                Text(item.text)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)

                // 三去向人工确认按钮（转任务 / 转错题 / 转知识笔记）
                HStack(spacing: DS.Spacing.tight) {
                    triageBtn("转今日任务", tint: DS.Palette.accent) {
                        triageLocal(item: item, target: "task")
                    }
                    triageBtn("转错题记录", tint: DS.Palette.warning) {
                        triageLocal(item: item, target: "mistake")
                    }
                    triageBtn("转知识笔记", tint: DS.Palette.success) {
                        triageLocal(item: item, target: "note")
                    }
                }
            }
        }
    }

    private func remoteInboxCard(item: RemoteInboxItem) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text("PC · \(item.source.uppercased())")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.success)
                    Spacer()
                    Text(item.status)
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text3)
                }
                Text(item.text)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                HStack(spacing: DS.Spacing.tight) {
                    triageBtn("转任务", tint: DS.Palette.accent) { triageRemote(item: item, target: "task") }
                    triageBtn("转错题", tint: DS.Palette.warning) { triageRemote(item: item, target: "mistake") }
                    triageBtn("转笔记", tint: DS.Palette.success) { triageRemote(item: item, target: "note") }
                }
            }
        }
    }

    private func triageBtn(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(DS.Typography.small.weight(.semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(tint.opacity(0.13))
                .overlay(Rectangle().stroke(tint.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func captureNow() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        InboxStore.add(text: text, source: "ios_lightning", store: store)
        draftText = ""
        GlobalToastCenter.shared.show("已入闪电收件箱（断网安全暂存）")

        Task {
            _ = await TodayOSCoreMonitor.postJSON(
                path: "api/v3/inbox/add",
                body: ["text": text, "source": "ios_lightning"],
                sync: sync,
                timeout: 4
            )
            await refreshRemoteInbox()
        }
    }

    private func triageLocal(item: InboxStore.Item, target: String) {
        let todayKey = TaskDate.taskKey(for: Date())
        switch target {
        case "task":
            store.addTask(date: todayKey, slot: "闪电分流", name: item.text, type: "任务", minutes: 20)
        case "mistake":
            store.mutate { root in
                var list = root["ios.inbox.mistakes"] as? [[String: Any]] ?? []
                list.insert(["id": item.id, "text": item.text, "at": TaskDate.stampFormatter.string(from: Date())], at: 0)
                root["ios.inbox.mistakes"] = list
            }
        default:
            store.mutate { root in
                var notes = root["笔记"] as? [[String: Any]] ?? []
                notes.insert(["id": item.id, "title": String(item.text.prefix(18)), "content": item.text, "at": TaskDate.stampFormatter.string(from: Date())], at: 0)
                root["笔记"] = notes
            }
        }
        InboxStore.remove(id: item.id, store: store)

        let label = target == "task" ? "今日任务" : (target == "mistake" ? "错题记录" : "知识笔记")
        GlobalToastCenter.shared.show("已分流至「\(label)」", undoTitle: "一键撤销") {
            InboxStore.add(text: item.text, source: item.source, original: item.original, store: store)
            GlobalToastCenter.shared.show("已撤回至闪电收件箱")
        }
    }

    private func triageRemote(item: RemoteInboxItem, target: String) {
        Task {
            let res = await TodayOSCoreMonitor.postJSON(
                path: "api/v3/inbox/triage",
                body: ["id": item.id, "target": target],
                sync: sync,
                timeout: 5
            )
            if (res?["ok"] as? Bool) == true {
                remoteItems.removeAll { $0.id == item.id }
                GlobalToastCenter.shared.show("已确认分流电脑端记录", undoTitle: "撤销") {
                    Task {
                        _ = await TodayOSCoreMonitor.postJSON(
                            path: "api/v3/inbox/undo",
                            body: ["id": item.id],
                            sync: sync,
                            timeout: 4
                        )
                        await refreshRemoteInbox()
                    }
                }
            }
        }
    }

    private func refreshRemoteInbox() async {
        syncing = true
        defer { syncing = false }
        guard let res = await TodayOSCoreMonitor.getJSON(path: "api/v3/inbox/list", sync: sync),
              let raw = res["items"] as? [[String: Any]] else {
            return
        }
        remoteItems = raw.compactMap { row in
            guard let id = row["id"] as? String,
                  let text = row["text"] as? String else { return nil }
            let status = (row["status"] as? String) ?? "pending"
            guard status == "pending" else { return nil }
            return RemoteInboxItem(
                id: id,
                text: text,
                source: (row["source"] as? String) ?? "pc",
                createdAt: (row["createdAt"] as? String) ?? "",
                status: status
            )
        }
    }
}
