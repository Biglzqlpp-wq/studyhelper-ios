import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

// MARK: - 电子书与漫画本地书架模型

enum ShelfMediaKind: String, Codable {
    case ebook
    case comic
}

struct LocalShelfItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var kind: ShelfMediaKind
    var fileNames: [String] // 电子书为单文件名；漫画为按顺序排列的多张图片文件名
    var progress: Double    // 0...1
    var addedAt: Date
}

@MainActor
final class BookshelfComicsStore: ObservableObject {
    static let shared = BookshelfComicsStore()
    @Published private(set) var items: [LocalShelfItem] = []

    private let metaKey = "todayos.bookshelf.items.v1"

    private var shelfDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TodayBookshelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        load()
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: metaKey),
           let arr = try? JSONDecoder().decode([LocalShelfItem].self, from: data) {
            items = arr
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: metaKey)
        }
    }

    func importTextBook(from url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.isEmpty ? "txt" : url.pathExtension.lowercased()
        let fileName = "book-\(UUID().uuidString.prefix(8)).\(ext)"
        let dst = shelfDir.appendingPathComponent(fileName)
        let data = try Data(contentsOf: url)
        try data.write(to: dst, options: .atomic)
        let title = url.deletingPathExtension().lastPathComponent
        let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .ebook, fileNames: [fileName], progress: 0, addedAt: Date())
        items.insert(item, at: 0)
        save()
    }

    func createComicChapter(title: String, imagesData: [Data]) {
        guard !imagesData.isEmpty else { return }
        var saved: [String] = []
        let prefix = "comic-\(UUID().uuidString.prefix(6))"
        for (idx, d) in imagesData.enumerated() {
            let fn = "\(prefix)-\(String(format: "%03d", idx)).jpg"
            let dst = shelfDir.appendingPathComponent(fn)
            if (try? d.write(to: dst, options: .atomic)) != nil {
                saved.append(fn)
            }
        }
        guard !saved.isEmpty else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = LocalShelfItem(
            id: UUID().uuidString,
            title: cleanTitle.isEmpty ? "本地漫画 \(items.filter { $0.kind == .comic }.count + 1)" : cleanTitle,
            kind: .comic,
            fileNames: saved,
            progress: 0,
            addedAt: Date()
        )
        items.insert(item, at: 0)
        save()
    }

    func updateProgress(id: String, progress: Double) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].progress = min(1.0, max(0.0, progress))
        save()
    }

    func delete(id: String) {
        if let item = items.first(where: { $0.id == id }) {
            for fn in item.fileNames {
                try? FileManager.default.removeItem(at: shelfDir.appendingPathComponent(fn))
            }
        }
        items.removeAll { $0.id == id }
        save()
    }

    func fileURL(for fileName: String) -> URL {
        shelfDir.appendingPathComponent(fileName)
    }

    func readText(for item: LocalShelfItem) -> String {
        guard let fn = item.fileNames.first else { return "" }
        let url = fileURL(for: fn)
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let s = try? String(contentsOf: url, encoding: gbk) { return s }
        return "（无法以 UTF-8/GBK 解码该文本文件，建议使用纯文本 .txt / .md 格式导入）"
    }
}

// MARK: - 电子书与漫画专页

struct BookshelfComicsPage: View {
    @ObservedObject private var shelf = BookshelfComicsStore.shared
    @State private var tabID: String = "ebook"
    @State private var showFileImporter = false
    @State private var showComicImporter = false
    @State private var comicTitle = ""
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var readingBook: LocalShelfItem? = nil
    @State private var readingComic: LocalShelfItem? = nil
    @State private var importNotice: String? = nil

    private var filteredItems: [LocalShelfItem] {
        let kind: ShelfMediaKind = (tabID == "comic") ? .comic : .ebook
        return shelf.items.filter { $0.kind == kind }
    }

    var body: some View {
        LSPage(no: "06", en: "LIBRARY & COMICS", title: "电子书与漫画馆",
               subtitle: "本地离线书架 · 护眼阅读器与竖屏无缝条漫。",
               sideTop: "\(shelf.items.count) 册", sideBottom: "SHELF", back: true) {

            SectionTopBar(
                scopeKey: "bookshelf_tabs",
                items: [
                    SectionTopBarItem(id: "ebook", title: "电子书书架", icon: "book.fill"),
                    SectionTopBarItem(id: "comic", title: "漫画条漫馆", icon: "photo.stack.fill")
                ],
                selectedID: $tabID
            )

            // 顶部快捷导入操作条
            HStack(spacing: 10) {
                Button {
                    DSHaptics.light()
                    showFileImporter = true
                } label: {
                    Label("导入电子书 (.txt/.md)", systemImage: "doc.badge.plus")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(DS.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.light()
                    showComicImporter = true
                } label: {
                    Label("导入漫画图集", systemImage: "photo.badge.plus")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(DS.Palette.card3)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DS.Palette.separator, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }

            if let msg = importNotice {
                Text(msg)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.success)
            }

            if filteredItems.isEmpty {
                IndustrialEmptyStateView(
                    code: tabID == "comic" ? "COMICS / EMPTY" : "EBOOK / EMPTY",
                    icon: tabID == "comic" ? "photo.stack" : "books.vertical",
                    title: tabID == "comic" ? "漫画书架还是空的" : "电子书书架还是空的",
                    guidance: tabID == "comic"
                        ? "点击上方「导入漫画图集」，从系统相册多选漫画分镜图片即可自动生成竖向条漫章节，支持离线护眼浏览。"
                        : "点击上方「导入电子书」，选择手机「文件」中的 .txt / .md 电子书即可加入书架，支持 5 种护眼主题与进度记忆。",
                    actionTitle: tabID == "comic" ? "立即导入漫画" : "立即导入电子书",
                    action: {
                        if tabID == "comic" { showComicImporter = true }
                        else { showFileImporter = true }
                    }
                )
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(filteredItems) { item in
                        shelfCard(item)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, .utf8PlainText, .text],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let first = urls.first {
                do {
                    try shelf.importTextBook(from: first)
                    tabID = "ebook"
                    importNotice = "已成功导入《\(first.deletingPathExtension().lastPathComponent)》"
                } catch {
                    importNotice = "导入失败：\(error.localizedDescription)"
                }
            }
        }
        .sheet(isPresented: $showComicImporter) {
            NavigationStack {
                Form {
                    Section("漫画章节名称") {
                        TextField("例如：第 01 话", text: $comicTitle)
                    }
                    Section("选择漫画图片（按勾选顺序排版）") {
                        PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 40, matching: .images) {
                            Label(selectedPhotos.isEmpty ? "从相册选择漫画页" : "已选 \(selectedPhotos.count) 页图片", systemImage: "photo.on.rectangle.angled")
                        }
                    }
                }
                .navigationTitle("导入漫画图集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showComicImporter = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("生成章节") {
                            Task {
                                var datas: [Data] = []
                                for p in selectedPhotos {
                                    if let d = try? await p.loadTransferable(type: Data.self) {
                                        datas.append(d)
                                    }
                                }
                                shelf.createComicChapter(title: comicTitle, imagesData: datas)
                                comicTitle = ""
                                selectedPhotos = []
                                tabID = "comic"
                                importNotice = "已生成漫画章节（\(datas.count) 页）"
                                showComicImporter = false
                            }
                        }
                        .disabled(selectedPhotos.isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .fullScreenCover(item: $readingBook) { book in
            LocalEbookReaderView(item: book)
        }
        .fullScreenCover(item: $readingComic) { comic in
            LocalComicStripReaderView(item: comic)
        }
    }

    private func shelfCard(_ item: LocalShelfItem) -> some View {
        Button {
            DSHaptics.light()
            if item.kind == .comic { readingComic = item }
            else { readingBook = item }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [DS.Palette.card3, DS.Palette.raised], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 112)
                    if item.kind == .comic, let fn = item.fileNames.first,
                       let img = UIImage(contentsOfFile: shelf.fileURL(for: fn).path) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 112)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: item.kind == .comic ? "photo.stack.fill" : "book.closed.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(DS.Palette.accent.opacity(0.65))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    Text(item.kind == .comic ? "\(item.fileNames.count) 页" : "\(Int(item.progress * 100))%")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.black.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(6)
                }

                Text(item.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack {
                    Text(item.kind == .comic ? "条漫" : "电子书")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Button {
                        shelf.delete(id: item.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.danger.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(DS.Palette.card)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DS.Palette.separator, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 护眼电子书阅读器

private struct LocalEbookReaderView: View {
    let item: LocalShelfItem
    @Environment(\.dismiss) private var dismiss
    @State private var theme: DriveReaderTheme = .night
    @State private var fontSize: CGFloat = 17
    @State private var contentText: String = ""

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold))
                    }
                    Text(item.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Spacer()
                    HStack(spacing: 10) {
                        Button("A-") { fontSize = max(13, fontSize - 1) }
                        Button("A+") { fontSize = min(26, fontSize + 1) }
                        Menu {
                            ForEach(DriveReaderTheme.allCases) { t in
                                Button(t.title) { theme = t }
                            }
                        } label: {
                            Image(systemName: "paintpalette")
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(theme.textColor)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(theme.background.opacity(0.95))

                ScrollView {
                    Text(contentText)
                        .font(.system(size: fontSize, design: .serif))
                        .foregroundStyle(theme.textColor)
                        .lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20).padding(.vertical, 16)
                }
            }
        }
        .onAppear {
            contentText = BookshelfComicsStore.shared.readText(for: item)
            BookshelfComicsStore.shared.updateProgress(id: item.id, progress: max(item.progress, 0.25))
        }
    }
}

// MARK: - 竖屏无缝条漫阅读器

private struct LocalComicStripReaderView: View {
    let item: LocalShelfItem
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1.0

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(item.fileNames, id: \.self) { fn in
                        if let img = UIImage(contentsOfFile: BookshelfComicsStore.shared.fileURL(for: fn).path) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .scaleEffect(zoom)
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in zoom = min(2.5, max(1.0, val)) }
                )
            }
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.65))
                        .clipShape(Circle())
                }
                Spacer()
                Text("\(item.title) · \(item.fileNames.count)P")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.black.opacity(0.65))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 16).padding(.top, 12)
        }
        .onAppear {
            BookshelfComicsStore.shared.updateProgress(id: item.id, progress: 1.0)
        }
    }
}
