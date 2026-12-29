import PhotosUI
import SwiftUI
import UIKit

// MARK: - 9 学科观察日志
//
// 拍照（或从相册选图）后自动带日期、科目与章节；可补一句备注。
// 元数据存主存档 `ios.observation`，图片只存本机 Documents，不上传。
// 期末切换「按章节汇总」，直接看每一章积累了多少条观察。

struct ObservationEntry: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var day: String
    var subject: String
    var chapter: String
    var note: String
    var imageFile: String
    var createdAt: String
}

struct ObservationLogPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var entries: [ObservationEntry] = []
    @State private var loaded = false
    @State private var showEditor = false
    @State private var showSummary = false
    @State private var previewEntry: ObservationEntry?

    private var subjects: [String] {
        Array(Set(entries.map(\.subject))).sorted()
    }

    var body: some View {
        LSPage(no: "LF-09", en: "OBSERVE",
               title: "学科观察日志",
               subtitle: "拍下来，自动带日期 / 科目 / 章节。",
               sideTop: "\(entries.count) 条",
               sideBottom: showSummary ? "TERM" : "LOG") {

            statCard

            LFSegmented(items: [false, true],
                        title: { $0 ? "按章节汇总" : "按时间明细" },
                        selection: $showSummary)

            if entries.isEmpty {
                EmptyStateView(icon: "camera.macro",
                               title: "还没有观察记录",
                               message: "拍一张课本插图、实验现象或错题，写上科目与章节，期末就能按章回看。")
            } else if showSummary {
                ForEach(subjects, id: \.self) { subject in
                    summaryCard(subject)
                }
            } else {
                ForEach(entries) { entry in
                    entryRow(entry)
                }
            }

            Button {
                showEditor = true
            } label: {
                Text("添加一条观察")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("存哪里")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("日期、科目、章节与备注随主存档同步；原图只留在这台设备的 Documents 里。换设备后条目仍在，图片需要重新拍。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear { loadIfNeeded() }
        .sheet(isPresented: $showEditor) {
            ObservationEditorSheet(
                existingChapters: chapterMap,
                onSave: { entry, image in
                    guard let file = LFImageStore.save(image, id: entry.id) else { return }
                    var saved = entry
                    saved.imageFile = file
                    entries.insert(saved, at: 0)
                    persist()
                }
            )
        }
        .sheet(item: $previewEntry) { entry in
            ObservationPreviewSheet(entry: entry)
        }
    }

    private var chapterMap: [String: [String]] {
        var map: [String: [String]] = [:]
        for entry in entries where !entry.chapter.isEmpty {
            if map[entry.subject]?.contains(entry.chapter) != true {
                map[entry.subject, default: []].append(entry.chapter)
            }
        }
        return map
    }

    private var statCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "LOG / 观察", tag: "\(subjects.count) 科")
                LSStatStrip(items: [
                    .init(value: "\(entries.count)", label: "总条数", hot: entries.count > 0),
                    .init(value: "\(chapterCount)", label: "覆盖章节"),
                    .init(value: "\(subjects.count)", label: "涉及科目")
                ])
            }
        }
    }

    private var chapterCount: Int {
        var set = Set<String>()
        for entry in entries where !entry.chapter.isEmpty {
            set.insert(entry.subject + "|" + entry.chapter)
        }
        return set.count
    }

    private func summaryCard(_ subject: String) -> some View {
        let rows = entries.filter { $0.subject == subject }
        var chapters: [String: [ObservationEntry]] = [:]
        for entry in rows {
            let chapter = entry.chapter.isEmpty ? "未分章节" : entry.chapter
            chapters[chapter, default: []].append(entry)
        }
        let ordered = chapters.keys.sorted()
        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Spacing.sm) {
                    Rectangle()
                        .fill(DS.Palette.subject(subject))
                        .frame(width: 3, height: 16)
                    Text(subject)
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("\(rows.count) 条")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                .padding(.bottom, DS.Spacing.tight)

                ForEach(ordered, id: \.self) { chapter in
                    let list = chapters[chapter] ?? []
                    HStack(spacing: DS.Spacing.sm) {
                        Text(chapter)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .lineLimit(1)
                        Rectangle()
                            .fill(DS.Palette.separator)
                            .frame(height: 1)
                        Text("\(list.count)")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.brass)
                        Text(latest(list))
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .padding(.vertical, DS.Spacing.sm)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }
            }
        }
    }

    private func entryRow(_ entry: ObservationEntry) -> some View {
        Button {
            previewEntry = entry
        } label: {
            DSCard(padding: DS.Spacing.control) {
                HStack(alignment: .top, spacing: DS.Spacing.control) {
                    thumbnail(entry)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        HStack(spacing: DS.Spacing.xs) {
                            Text(entry.subject)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.subject(entry.subject))
                            Text(entry.chapter.isEmpty ? "未分章节" : entry.chapter)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                                .lineLimit(1)
                        }
                        Text(entry.day)
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.text5)
                        if !entry.note.isEmpty {
                            Text(entry.note)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .lineSpacing(2)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        delete(entry)
                    } label: {
                        Image(systemName: "trash")
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.text5)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func thumbnail(_ entry: ObservationEntry) -> some View {
        Group {
            if let image = LFImageStore.load(entry.imageFile) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    DS.Palette.card3
                    Image(systemName: "photo")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
        .frame(width: 62, height: 62)
        .clipped()
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func latest(_ list: [ObservationEntry]) -> String {
        list.map(\.day).sorted().last ?? ""
    }

    private func delete(_ entry: ObservationEntry) {
        LFImageStore.delete(entry.imageFile)
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        entries = LFStorage.value([ObservationEntry].self,
                                  key: "ios.observation",
                                  store: store) ?? []
        entries.sort { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        LFStorage.save(entries, key: "ios.observation", store: store)
    }
}

// MARK: - 新增

private struct ObservationEditorSheet: View {
    let existingChapters: [String: [String]]
    let onSave: (ObservationEntry, UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var subject = "生物"
    @State private var chapter = ""
    @State private var note = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var cameraImage: UIImage?
    @State private var showCamera = false
    @State private var error: String?

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "生物", "地理"]

    var body: some View {
        NavigationStack {
            ZStack {
                LSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        Text("新增观察 · \(LFDate.dayKey())")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)

                        HStack(spacing: DS.Spacing.sm) {
                            Text("科目")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                            Menu {
                                ForEach(subjects, id: \.self) { name in
                                    Button(name) { subject = name }
                                }
                            } label: {
                                Text(subject)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                    .padding(.horizontal, DS.Spacing.control)
                                    .padding(.vertical, DS.Spacing.tight)
                                    .background(DS.Palette.card3)
                            }
                            Spacer()
                        }

                        TextField("章节 / 单元，例如：必修二 第三章", text: $chapter)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.small)
                            .padding(DS.Spacing.sm)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                        if let chapters = existingChapters[subject], !chapters.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.xs) {
                                    ForEach(chapters, id: \.self) { name in
                                        Button {
                                            chapter = name
                                        } label: {
                                            Chip(text: name, tint: DS.Palette.text4)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        TextField("备注：看到了什么、和哪道题有关", text: $note, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.small)
                            .lineLimit(2...5)
                            .padding(DS.Spacing.sm)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                        photoBox

                        HStack(spacing: DS.Spacing.sm) {
                            PhotosPicker(selection: $pickerItem, matching: .images) {
                                Text("从相册选图")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button {
                                showCamera = true
                            } label: {
                                Text(LFCameraPicker.isAvailable ? "拍照" : "相机不可用")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                            .disabled(!LFCameraPicker.isAvailable)
                        }

                        if let error {
                            Text(error)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.danger)
                        }

                        Button {
                            save()
                        } label: {
                            Text("保存观察")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                    .padding(DS.Spacing.lg)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .presentationDetents([.large])
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                    error = nil
                } else {
                    error = "这张图读不出来，换一张试试。"
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            LFCameraPicker(image: Binding(
                get: { cameraImage },
                set: { image in
                    cameraImage = image
                    if let image { selectedImage = image; error = nil }
                }
            ))
        }
    }

    private var photoBox: some View {
        ZStack {
            Rectangle()
                .fill(DS.Palette.card3.opacity(0.35))
                .overlay {
                    Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(DS.Palette.hairline)
                }
            if let selectedImage {
                Image(uiImage: selectedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .clipped()
            } else {
                VStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "camera.viewfinder")
                        .font(DS.Typography.title)
                        .foregroundStyle(DS.Palette.text5)
                    Text("拍照或选图后显示在这里")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 220)
    }

    private func save() {
        guard let selectedImage else {
            error = "先拍一张或选一张图。"
            return
        }
        let trimmedChapter = chapter.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = ObservationEntry(day: LFDate.dayKey(),
                                     subject: subject,
                                     chapter: trimmedChapter,
                                     note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                     imageFile: "",
                                     createdAt: TaskDate.stampFormatter.string(from: Date()))
        onSave(entry, selectedImage)
        dismiss()
    }
}

// MARK: - 预览

private struct ObservationPreviewSheet: View {
    let entry: ObservationEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                LSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        if let image = LFImageStore.load(entry.imageFile) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        } else {
                            EmptyStateView(icon: "photo", title: "原图不在这台设备上",
                                           message: "条目同步过来了，但图片只存在拍摄设备。")
                        }
                        HStack(spacing: DS.Spacing.tight) {
                            Chip(text: entry.subject, tint: DS.Palette.subject(entry.subject))
                            Chip(text: entry.chapter.isEmpty ? "未分章节" : entry.chapter)
                            Chip(text: entry.day)
                        }
                        if !entry.note.isEmpty {
                            Text(entry.note)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(4)
                        }
                    }
                    .padding(DS.Spacing.lg)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .presentationDetents([.large])
    }
}