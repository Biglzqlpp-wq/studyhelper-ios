import SwiftUI
import UIKit

/// 笔记列表：区分「原件」「识别文本」「原件 + 识别文本」，
/// 原件存在本机 Documents，可预览、删除，也可对原件补跑 OCR。
struct NotesPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var notes: [NoteItem] = []
    @State private var thumbs: [String: UIImage] = [:]
    @State private var busyId: String?
    @State private var previewImage: UIImage?
    @State private var deleteTarget: NoteItem?
    @State private var errorText: String?
    @State private var message: String?
    @State private var writingNote: NoteItem?
    @State private var writingText = ""
    @State private var writingOriginal = ""

    private struct NoteItem: Identifiable {
        let id: String
        let text: String
        let mode: String
        let at: String
        let attachments: [NoteAttachmentFile]
        let original: String
        let isPrivate: Bool

        var badge: String {
            switch mode {
            case "original": return "原件"
            case "mixed": return "原件 + 识别文本"
            default: return "识别文本"
            }
        }
    }

    var body: some View {
        LSPage(no: "02", en: "NOTES", title: "笔记",
               subtitle: "原件与识别文本分开存；原件可随时补 OCR。",
               sideTop: "\(notes.count) ITEMS", sideBottom: "LOCAL", back: true) {
            LSSection(index: "01", title: "最近笔记", trailing: "\(notes.count)")

            if notes.isEmpty {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("还没有笔记。")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text2)
                        Text("到「学习 → 识图导入」，选「原版上传」存原件，或选「识别文字」存文本。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineSpacing(3)
                    }
                }
            } else {
                VStack(spacing: DS.Spacing.sm) {
                    ForEach(notes) { note in
                        noteCard(note)
                    }
                }
            }

            if let errorText {
                ErrorBanner(message: errorText, onRetry: { reload() })
            }
        }
        .onAppear { reload() }
        .onChange(of: store.dataVersion) { _, _ in reload() }
        .fullScreenCover(isPresented: Binding(
            get: { previewImage != nil },
            set: { if !$0 { previewImage = nil } }
        )) {
            if let image = previewImage {
                previewSheet(image)
            }
        }
        .sheet(isPresented: Binding(
            get: { writingNote != nil },
            set: { if !$0 { writingNote = nil } }
        )) {
            if let note = writingNote {
                NoteWritingSheet(noteID: note.id,
                                 initialText: writingText,
                                 initialOriginal: writingOriginal)
            }
        }
        .confirmationDialog("删除这条笔记？原件也会一并删除。",
                            isPresented: Binding(
                                get: { deleteTarget != nil },
                                set: { if !$0 { deleteTarget = nil } }
                            ),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let note = deleteTarget { delete(note) }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        }
        .alert("提示", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - 卡片

    private func noteCard(_ note: NoteItem) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(note.badge)
                        .font(DS.Typography.tag)
                        .tracking(0.8)
                        .foregroundStyle(badgeColor(note.mode))
                        .padding(.horizontal, DS.Spacing.tight)
                        .padding(.vertical, DS.Spacing.xxs)
                        .background(badgeColor(note.mode).opacity(0.12))
                        .overlay(Rectangle().stroke(badgeColor(note.mode).opacity(0.35), lineWidth: 1))
                    if note.isPrivate {
                        Text("私密")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.xs)
                            .padding(.vertical, DS.Spacing.xxs)
                            .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.4), lineWidth: 1))
                    }
                    Spacer()
                    Text(note.at)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }

                if !note.text.isEmpty {
                    Text(note.text)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text3)
                        .lineLimit(4)
                        .lineSpacing(3)
                }

                if !note.attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(note.attachments) { attachment in
                                Button {
                                    previewImage = thumbs[attachment.file]
                                } label: {
                                    ZStack {
                                        Rectangle().fill(DS.Palette.card3)
                                        if let image = thumbs[attachment.file] {
                                            Image(uiImage: image)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            Image(systemName: "photo")
                                                .font(DS.Typography.caption)
                                                .foregroundStyle(DS.Palette.text5)
                                        }
                                    }
                                    .frame(width: 64, height: 64)
                                    .clipped()
                                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Text("\(note.attachments.count) 张原件 · \(sizeText(note))")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }

                HStack(spacing: DS.Spacing.tight) {
                    if !note.attachments.isEmpty {
                        Button {
                            Task { await runOCR(note) }
                        } label: {
                            Text(busyId == note.id ? "识别中…" : (note.text.isEmpty ? "补 OCR" : "重跑 OCR"))
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(busyId != nil)
                    }
                    if !note.text.isEmpty {
                        Button {
                            writingText = note.text
                            writingOriginal = note.original
                            writingNote = note
                        } label: {
                            Text("写作工具")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                    Button {
                        togglePrivate(note)
                    } label: {
                        Image(systemName: note.isPrivate ? "lock.fill" : "lock.open")
                            .font(DS.Typography.micro.weight(.medium))
                            .foregroundStyle(note.isPrivate ? DS.Palette.brass : DS.Palette.text4)
                            .padding(DS.Spacing.tight)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        deleteTarget = note
                    } label: {
                        Image(systemName: "trash")
                            .font(DS.Typography.micro.weight(.medium))
                            .foregroundStyle(DS.Palette.danger)
                            .padding(DS.Spacing.tight)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func badgeColor(_ mode: String) -> Color {
        switch mode {
        case "original": return DS.Palette.brass
        case "mixed": return DS.Palette.success
        default: return DS.Palette.cold
        }
    }

    private func previewSheet(_ image: UIImage) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(DS.Spacing.md)
            VStack {
                HStack {
                    Spacer()
                    Button {
                        previewImage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(DS.Spacing.md)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
    }

    private func sizeText(_ note: NoteItem) -> String {
        let bytes = note.attachments.reduce(0) { $0 + $1.bytes }
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
        return "\(max(1, bytes / 1024)) KB"
    }

    // MARK: - 数据

    @MainActor
    private func reload() {
        let raw = store.rawValue(forKey: "ios.notes") as? [[String: Any]] ?? []
        var parsed: [NoteItem] = []
        var cache: [String: UIImage] = [:]
        for dict in raw {
            guard let id = dict["id"] as? String else { continue }
            let text = dict["text"] as? String ?? ""
            let files = (dict["attachments"] as? [[String: Any]] ?? []).compactMap { item -> NoteAttachmentFile? in
                guard let file = item["file"] as? String else { return nil }
                let attachment = NoteAttachmentFile(file: file,
                                                    name: item["name"] as? String ?? file,
                                                    bytes: item["bytes"] as? Int ?? 0,
                                                    type: item["type"] as? String ?? "image/jpeg")
                if cache[file] == nil {
                    cache[file] = NoteAttachmentStore.image(attachment, space: store.spaceFileToken)
                }
                return attachment
            }
            let mode: String
            if let declared = dict["mode"] as? String {
                mode = declared
            } else if !files.isEmpty {
                mode = text.isEmpty ? "original" : "mixed"
            } else {
                mode = "ocr"
            }
            parsed.append(NoteItem(id: id,
                                   text: text,
                                   mode: mode,
                                   at: dict["at"] as? String ?? "",
                                   attachments: files,
                                   original: dict["original"] as? String ?? "",
                                   isPrivate: (dict["private"] as? Bool) ?? false))
        }
        notes = parsed
        thumbs = cache
    }

    @MainActor
    private func togglePrivate(_ note: NoteItem) {
        store.mutate { root in
            var rows = root["ios.notes"] as? [[String: Any]] ?? []
            guard let index = rows.firstIndex(where: { ($0["id"] as? String) == note.id }) else { return }
            rows[index]["private"] = !note.isPrivate
            rows[index]["privateAt"] = note.isPrivate ? "" : TaskDate.stampFormatter.string(from: Date())
            root["ios.notes"] = rows
        }
        reload()
    }

    private func runOCR(_ note: NoteItem) async {
        guard busyId == nil else { return }
        busyId = note.id
        errorText = nil
        var lines: [String] = []
        do {
            for attachment in note.attachments {
                guard let image = NoteAttachmentStore.image(attachment, space: store.spaceFileToken) else { continue }
                lines.append(contentsOf: try await OCRService.recognize(image: image))
            }
            let merged = lines
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !merged.isEmpty else {
                errorText = "没有从原件里识别到文字；换一张更清晰的图再试。"
                busyId = nil
                return
            }
            store.mutate { root in
                var list = root["ios.notes"] as? [[String: Any]] ?? []
                if let index = list.firstIndex(where: { ($0["id"] as? String) == note.id }) {
                    list[index]["text"] = merged
                    list[index]["mode"] = "mixed"
                    list[index]["ocrAt"] = TaskDate.stampFormatter.string(from: Date())
                    root["ios.notes"] = list
                }
            }
            message = "已对照原图与增强副本补跑 OCR（\(merged.count) 字）。"
        } catch {
            errorText = "补 OCR 失败：\(error.localizedDescription)"
        }
        busyId = nil
    }

    @MainActor
    private func delete(_ note: NoteItem) {
        NoteAttachmentStore.delete(note.attachments, space: store.spaceFileToken)
        store.mutate { root in
            var list = root["ios.notes"] as? [[String: Any]] ?? []
            list.removeAll { ($0["id"] as? String) == note.id }
            root["ios.notes"] = list
        }
        reload()
        message = "已删除这条笔记及其原件。"
    }
}
