import SwiftUI

/// 更新日志：查看已发布记录，并追加一条新的版本日志。
struct AdminChangelogView: View {
    @EnvironmentObject private var sync: SyncEngine

    @State private var phase: AdminPhase = .idle
    @State private var entries: [ChangelogEntry] = []
    @State private var version = ""
    @State private var build = ""
    @State private var date = AdminChangelogView.today
    @State private var itemsText = ""
    @State private var publishing = false
    @State private var notice: String?

    var body: some View {
        LSPage(no: "02", en: "LOG", title: "更新日志",
               subtitle: "服务端 changelog.json 的读写入口。",
               sideTop: "CHANGELOG", sideBottom: "\(entries.count)") {
            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "读取更新日志…")
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
            case .ready:
                if entries.isEmpty {
                    DSCard {
                        Text("还没有更新日志记录。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                } else {
                    VStack(spacing: DS.Spacing.control) {
                        ForEach(entries) { entry in
                            entryCard(entry)
                        }
                    }
                }
            }

            LSSection(index: "01", title: "追加一条", trailing: "PUBLISH")
                .padding(.top, DS.Spacing.lg)

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    field("版本号", text: $version, placeholder: "例如 0.4.7")
                    field("构建号", text: $build, placeholder: "可留空")
                    field("日期", text: $date, placeholder: "YYYY-MM-DD")

                    Text("更新内容（一行一条）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)

                    TextEditor(text: $itemsText)
                        .font(DS.Typography.small.monospaced())
                        .foregroundStyle(DS.Palette.text2)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 120)
                        .padding(DS.Spacing.tight)
                        .studyPanel(DS.Palette.card3)
                }
            }

            Button {
                Task { await publish() }
            } label: {
                Text(publishing ? "写入中…" : "写入更新日志").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(publishing || version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.top, DS.Spacing.control)

            if let notice {
                AdminNotice(text: notice, tint: notice.hasPrefix("已写入") ? DS.Palette.success : DS.Palette.danger)
                    .padding(.top, DS.Spacing.control)
            }
        }
        .task { await load() }
    }

    private func entryCard(_ entry: ChangelogEntry) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                    Text("v" + entry.version)
                        .font(DS.Typography.caption.monospaced().weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    if let buildLabel = entry.buildLabel {
                        AdminTag(text: buildLabel)
                    }
                    Spacer(minLength: 0)
                    Text(entry.date ?? "—")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text4)
                }
                ForEach(Array(entry.itemList.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Rectangle()
                            .fill(DS.Palette.accent.opacity(0.75))
                            .frame(width: 4, height: 1.5)
                            .padding(.top, DS.Spacing.tight)
                        Text(line)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func field(_ label: String, text binding: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: DS.Spacing.control) {
            Text(label)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .frame(width: 52, alignment: .leading)
            TextField(placeholder, text: binding)
                .textFieldStyle(.plain)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text1)
                .padding(DS.Spacing.sm)
                .background(DS.Palette.card3)
        }
    }

    private func load() async {
        phase = .loading
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务。")
            return
        }
        do {
            let r = try await client.adminChangelog(limit: 50)
            entries = r.entries ?? []
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func publish() async {
        let v = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        let lines = itemsText
            .split(whereSeparator: { $0.isNewline })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else {
            notice = "至少写一条更新内容。"
            return
        }
        publishing = true
        notice = nil
        defer { publishing = false }
        guard let client = await sync.activeClient() else {
            notice = "连不上电脑端服务。"
            return
        }
        do {
            _ = try await client.adminAppendChangelog(version: v, build: build, date: date, items: lines)
            notice = "已写入更新日志：v\(v)"
            version = ""
            build = ""
            itemsText = ""
            date = Self.today
            await load()
        } catch {
            notice = "写入失败：\(error.localizedDescription)"
        }
    }

    private static var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
