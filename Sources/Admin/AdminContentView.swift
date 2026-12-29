import SwiftUI

/// 热更新发布：内容本身由服务端文件驱动，发布动作会清掉缓存并回最新版本号，
/// 各端下次拉 manifest 就能看到新内容。
struct AdminContentView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var status: AdminContentStatus?
    @State private var publishing = false
    @State private var notice: String?

    var body: some View {
        LSPage(no: "05", en: "CONTENT", title: "热更新发布",
               subtitle: "文件驱动的内容，发布即刷新缓存并回最新版本。",
               sideTop: "DATASET", sideBottom: status?.manifestVersion?.prefix(8).description ?? "—") {
            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "读取内容数据集…")
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
            case .ready:
                if let status {
                    summary(status)
                    datasets(status)
                }
            }

            Button {
                Task { await publish() }
            } label: {
                Text(publishing ? "发布中…" : "发布热更新").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(publishing)
            .padding(.top, DS.Spacing.md)

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("已发布") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }
        }
        .task { await load() }
    }

    private func summary(_ status: AdminContentStatus) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 0) {
                AdminKVRow(label: "manifest 版本",
                           value: status.manifestVersion?.prefix(16).description ?? "—",
                           tint: DS.Palette.text1)
                AdminKVRow(label: "数据集数量", value: "\(status.datasets?.count ?? 0) 个")
                AdminKVRow(label: "生成时间", value: AdminFormat.time(status.generatedAt))
                AdminKVRow(label: "最近发布", value: AdminFormat.time(status.publishedAt), last: true)
            }
        }
    }

    private func datasets(_ status: AdminContentStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LSSection(index: "01", title: "当前数据集", trailing: "ROWS")
                .padding(.top, DS.Layout.gutter)

            VStack(spacing: DS.Spacing.sm) {
                ForEach(status.datasets ?? []) { d in
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            HStack(spacing: DS.Spacing.sm) {
                                Text(d.title ?? d.id)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Spacer(minLength: 0)
                                AdminTag(text: d.kind ?? "dataset")
                            }
                            HStack(spacing: DS.Spacing.control) {
                                Text(d.id)
                                    .font(DS.Typography.micro.monospaced())
                                    .foregroundStyle(DS.Palette.text4)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Text("\(d.count ?? 0) 条")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text3)
                                Text(d.version?.prefix(8).description ?? "—")
                                    .font(DS.Typography.micro.monospaced())
                                    .foregroundStyle(DS.Palette.text4)
                            }
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        phase = .loading
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务。")
            return
        }
        do {
            status = try await client.adminContentStatus()
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func publish() async {
        publishing = true
        notice = nil
        defer { publishing = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            let r = try await client.adminPublishContent()
            status = r
            phase = .ready
            notice = "已发布：manifest 版本 \(r.manifestVersion?.prefix(12).description ?? "—")"
        } catch {
            notice = "发布失败：\(error.localizedDescription)"
        }
    }
}
