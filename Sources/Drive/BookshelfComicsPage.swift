import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import Compression
import PDFKit

// MARK: - 零依赖原生 ZIP / CBZ / EPUB 解析器（支持 Stored & Deflate）

enum MiniZipReader {
    struct Entry {
        let name: String
        let data: Data
    }

    static func extractEntries(from zipData: Data) -> [Entry] {
        let bytes = [UInt8](zipData)
        let total = bytes.count
        guard total >= 22 else { return [] }

        // 查找 End of Central Directory (0x06054b50)
        var eocdPos = -1
        let minPos = max(0, total - 65557)
        var i = total - 22
        while i >= minPos {
            if bytes[i] == 0x50 && bytes[i+1] == 0x4b && bytes[i+2] == 0x05 && bytes[i+3] == 0x06 {
                eocdPos = i
                break
            }
            i -= 1
        }
        guard eocdPos >= 0 else { return [] }

        func u16(_ off: Int) -> Int {
            Int(bytes[off]) | (Int(bytes[off + 1]) << 8)
        }
        func u32(_ off: Int) -> Int {
            Int(bytes[off]) | (Int(bytes[off + 1]) << 8) | (Int(bytes[off + 2]) << 16) | (Int(bytes[off + 3]) << 24)
        }

        let cdCount = u16(eocdPos + 10)
        let cdOffset = u32(eocdPos + 16)
        guard cdOffset >= 0 && cdOffset < total else { return [] }

        var results: [Entry] = []
        var cursor = cdOffset
        for _ in 0..<cdCount {
            guard cursor + 46 <= total,
                  bytes[cursor] == 0x50 && bytes[cursor+1] == 0x4b && bytes[cursor+2] == 0x01 && bytes[cursor+3] == 0x02 else {
                break
            }
            let method = u16(cursor + 10)
            let compSize = u32(cursor + 20)
            let uncompSize = u32(cursor + 24)
            let nameLen = u16(cursor + 28)
            let extraLen = u16(cursor + 30)
            let commentLen = u16(cursor + 32)
            let localHeaderOff = u32(cursor + 42)

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= total else { break }
            let name = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8)
                ?? String(bytes: bytes[nameStart..<nameEnd], encoding: .isoLatin1)
                ?? "file"

            cursor = nameEnd + extraLen + commentLen

            // 跳过目录、隐藏 macOS 元数据文件
            if name.hasSuffix("/") || name.contains("__MACOSX/") || name.split(separator: "/").last?.hasPrefix("._") == true {
                continue
            }
            guard localHeaderOff + 30 <= total,
                  bytes[localHeaderOff] == 0x50 && bytes[localHeaderOff+1] == 0x4b && bytes[localHeaderOff+2] == 0x03 && bytes[localHeaderOff+3] == 0x04 else {
                continue
            }
            let lhNameLen = u16(localHeaderOff + 26)
            let lhExtraLen = u16(localHeaderOff + 28)
            let dataStart = localHeaderOff + 30 + lhNameLen + lhExtraLen
            let dataEnd = dataStart + compSize
            guard dataStart >= 0 && dataEnd <= total && compSize >= 0 else { continue }

            if method == 0 {
                results.append(Entry(name: name, data: Data(bytes[dataStart..<dataEnd])))
            } else if method == 8 && uncompSize > 0 && uncompSize <= 64 * 1024 * 1024 {
                let compSlice = Data(bytes[dataStart..<dataEnd])
                if let inflated = inflateRaw(compSlice, expectedSize: uncompSize) {
                    results.append(Entry(name: name, data: inflated))
                }
            }
        }
        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func inflateRaw(_ data: Data, expectedSize: Int) -> Data? {
        let dstCap = max(expectedSize + 64, 4096)
        var dst = Data(count: dstCap)
        let decodedSize = dst.withUnsafeMutableBytes { dstPtr -> Int in
            guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return data.withUnsafeBytes { srcPtr -> Int in
                guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(dstBase, dstCap, srcBase, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedSize > 0 else { return nil }
        dst.count = decodedSize
        return dst
    }

    static func stripHTML(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<(br|/p|/div|/h[1-6]|/li)[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 电子书与漫画本地书架模型

enum ShelfMediaKind: String, Codable {
    case ebook
    case comic
    case pdf
}

struct LocalShelfItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var kind: ShelfMediaKind
    var fileNames: [String]
    var progress: Double
    var addedAt: Date
    var sourceTag: String?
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

    private init() { load() }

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

    /// 通用智能导入入口：自动识别 .txt / .md / .pdf / .epub / .zip / .cbz / 单张图片
    @discardableResult
    func importAnyFile(from url: URL, customTitle: String? = nil, sourceTag: String = "本地") throws -> LocalShelfItem {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        let rawData = try Data(contentsOf: url)
        let baseTitle = (customTitle?.isEmpty == false ? customTitle! : url.deletingPathExtension().lastPathComponent)
            .replacingOccurrences(of: "[推送]", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return try importRawData(rawData, fileExt: ext, title: baseTitle.isEmpty ? "未命名文档" : baseTitle, sourceTag: sourceTag)
    }

    @discardableResult
    func importRawData(_ data: Data, fileExt: String, title: String, sourceTag: String) throws -> LocalShelfItem {
        let ext = fileExt.lowercased()
        // 1. PDF 直接归档
        if ext == "pdf" {
            let fn = "pdf-\(UUID().uuidString.prefix(8)).pdf"
            try data.write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
            let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .pdf, fileNames: [fn], progress: 0, addedAt: Date(), sourceTag: sourceTag)
            items.insert(item, at: 0)
            save()
            return item
        }

        // 2. ZIP / CBZ / EPUB 压缩包自动解压识别（漫画图集 vs 电子书文本）
        if ["zip", "cbz", "epub"].contains(ext) {
            let entries = MiniZipReader.extractEntries(from: data)
            let imageExts: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic"]
            let textExts: Set<String> = ["txt", "md", "html", "xhtml", "htm"]

            let imgEntries = entries.filter { e in
                let pe = (e.name as NSString).pathExtension.lowercased()
                return imageExts.contains(pe)
            }
            let textEntries = entries.filter { e in
                let pe = (e.name as NSString).pathExtension.lowercased()
                return textExts.contains(pe)
            }

            if ext != "epub" && !imgEntries.isEmpty {
                var saved: [String] = []
                let prefix = "zipcomic-\(UUID().uuidString.prefix(6))"
                for (idx, ent) in imgEntries.prefix(300).enumerated() {
                    let pe = (ent.name as NSString).pathExtension.lowercased()
                    let fn = "\(prefix)-\(String(format: "%04d", idx)).\(pe.isEmpty ? "jpg" : pe)"
                    try ent.data.write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
                    saved.append(fn)
                }
                let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .comic, fileNames: saved, progress: 0, addedAt: Date(), sourceTag: "\(sourceTag)·压缩包")
                items.insert(item, at: 0)
                save()
                return item
            } else if !textEntries.isEmpty {
                var combined: [String] = []
                for ent in textEntries {
                    let pe = (ent.name as NSString).pathExtension.lowercased()
                    let rawStr = decodeText(ent.data)
                    let clean = (pe == "html" || pe == "xhtml" || pe == "htm") ? MiniZipReader.stripHTML(rawStr) : rawStr
                    if !clean.isEmpty { combined.append(clean) }
                }
                let mergedText = combined.joined(separator: "\n\n────────────\n\n")
                let fn = "ebook-\(UUID().uuidString.prefix(8)).txt"
                try Data(mergedText.utf8).write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
                let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .ebook, fileNames: [fn], progress: 0, addedAt: Date(), sourceTag: ext == "epub" ? "\(sourceTag)·EPUB" : "\(sourceTag)·压缩包")
                items.insert(item, at: 0)
                save()
                return item
            } else {
                throw NSError(domain: "Bookshelf", code: 415, userInfo: [NSLocalizedDescriptionKey: "压缩包中未检测到支持的图片或文本章节（支持标准 ZIP/CBZ/EPUB）"])
            }
        }

        // 3. 单张图片归入漫画
        if ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) {
            let fn = "img-\(UUID().uuidString.prefix(8)).\(ext)"
            try data.write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
            let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .comic, fileNames: [fn], progress: 0, addedAt: Date(), sourceTag: sourceTag)
            items.insert(item, at: 0)
            save()
            return item
        }

        // 4. 默认按纯文本电子书导入（自动识别 UTF-8 / GBK）
        let fn = "book-\(UUID().uuidString.prefix(8)).txt"
        try data.write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
        let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .ebook, fileNames: [fn], progress: 0, addedAt: Date(), sourceTag: sourceTag)
        items.insert(item, at: 0)
        save()
        return item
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
            addedAt: Date(),
            sourceTag: "相册"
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
        guard let fn = item.fileNames.first,
              let data = try? Data(contentsOf: fileURL(for: fn)) else { return "" }
        return decodeText(data)
    }

    private func decodeText(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let s = String(data: data, encoding: gbk) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        return "（无法以 UTF-8/GBK 解码该文本，建议使用 .txt / .md / .epub / .pdf / .zip / .cbz 格式）"
    }
}

// MARK: - 电子书与漫画专页（支持本地/第三方云盘文件、内置云盘/电脑推送、直链URL、压缩包自动解压）

struct BookshelfComicsPage: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var shelf = BookshelfComicsStore.shared
    @State private var tabID: String = "all"
    @State private var showFileImporter = false
    @State private var showComicImporter = false
    @State private var showCloudDriveImporter = false
    @State private var showURLImporter = false
    @State private var comicTitle = ""
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var readingBook: LocalShelfItem? = nil
    @State private var readingComic: LocalShelfItem? = nil
    @State private var readingPDF: LocalShelfItem? = nil
    @State private var importNotice: String? = nil

    private var filteredItems: [LocalShelfItem] {
        let base: [LocalShelfItem]
        switch tabID {
        case "ebook": base = shelf.items.filter { $0.kind == .ebook || $0.kind == .pdf }
        case "comic": base = shelf.items.filter { $0.kind == .comic }
        default:      base = shelf.items
        }
        // 薄弱科知识图谱联动：命中当前薄弱科的讲义/资料自动置顶
        return base.sorted { a, b in
            let sa = TodayDeepIntelligenceEngine.shared.bookRelevanceScore(a.title)
            let sb = TodayDeepIntelligenceEngine.shared.bookRelevanceScore(b.title)
            if sa != sb { return sa > sb }
            return a.addedAt > b.addedAt
        }
    }

    var body: some View {
        LSPage(no: "06", en: "LIBRARY & COMICS", title: "电子书与漫画馆",
               subtitle: "支持 ZIP/CBZ/EPUB/PDF/TXT · 本地、云盘与电脑一键推送。",
               sideTop: "\(shelf.items.count) 册", sideBottom: "SHELF", back: true) {

            // 电子书与漫画馆工业艺术视觉头卡
            let isDay = (colorScheme == .light)
            VStack(alignment: .leading, spacing: 4) {
                Text("LIBRARY & COMICS · 静谧阅读馆")
                    .font(DS.Typography.tag)
                    .foregroundStyle(isDay ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                Text("电子书书架 · 护眼阅读 / PDF / 压缩包条漫")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                Text("支持本地/iCloud/百度阿里云盘文件、内置云盘与电脑推送")
                    .font(.system(size: 11))
                    .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.76))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
            .background {
                Color.clear
                    .overlay {
                        Image(isDay ? "IndustrialBooksBannerDay" : "IndustrialBooksBannerNight")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: isDay
                                ? [Color.white.opacity(0.92), Color.white.opacity(0.55), Color.white.opacity(0.08)]
                                : [Color(hex: 0x0B0E14, opacity: 0.88), Color(hex: 0x0B0E14, opacity: 0.55), Color(hex: 0x0B0E14, opacity: 0.15)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

            SectionTopBar(
                scopeKey: "bookshelf_tabs",
                items: [
                    SectionTopBarItem(id: "all", title: "全部书架", icon: "books.vertical.fill"),
                    SectionTopBarItem(id: "ebook", title: "电子书/PDF", icon: "book.fill"),
                    SectionTopBarItem(id: "comic", title: "漫画/压缩包", icon: "photo.stack.fill")
                ],
                selectedID: $tabID
            )

            // 4 渠道导入矩阵（本地/其他云盘、内置云盘/电脑推送、直链URL、相册图集）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                importActionBtn(icon: "folder.badge.plus", title: "本地 / 其他云盘", sub: "ZIP/CBZ/EPUB/PDF/TXT", primary: true) {
                    showFileImporter = true
                }
                importActionBtn(icon: "desktopcomputer.and.arrow.down", title: "内置云盘 / 电脑推送", sub: "一键接收电脑推送书目", primary: false) {
                    showCloudDriveImporter = true
                }
                importActionBtn(icon: "link.badge.plus", title: "云盘直链导入", sub: "粘贴 URL 下载并自动解压", primary: false) {
                    showURLImporter = true
                }
                importActionBtn(icon: "photo.badge.plus", title: "相册多图建漫画", sub: "自由选图生成条漫章节", primary: false) {
                    showComicImporter = true
                }
            }

            if let msg = importNotice {
                Text(msg)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.success)
            }

            if filteredItems.isEmpty {
                IndustrialEmptyStateView(
                    code: "SHELF / READY",
                    icon: "books.vertical",
                    title: "书架还没有藏书或漫画",
                    guidance: "支持直接导入 .zip / .cbz 漫画压缩包、.epub / .pdf / .txt 电子书；点「本地/其他云盘」可从 iCloud/百度/阿里云盘选文件，点「内置云盘/电脑推送」可直接拉取电脑端推送过来的书目。",
                    actionTitle: "从本地 / 云盘导入",
                    action: { showFileImporter = true }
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
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                var okCount = 0
                var lastErr: String? = nil
                for u in urls {
                    do {
                        _ = try shelf.importAnyFile(from: u, sourceTag: "文件/云盘")
                        okCount += 1
                    } catch {
                        lastErr = error.localizedDescription
                    }
                }
                if okCount > 0 {
                    importNotice = "成功导入 \(okCount) 本书目/压缩包"
                } else if let lastErr {
                    importNotice = "导入失败：\(lastErr)"
                }
            }
        }
        .sheet(isPresented: $showCloudDriveImporter) {
            CloudDriveBookImportSheet(onImported: { title in
                importNotice = "已从内置云盘/电脑推送导入《\(title)》"
            })
            .environmentObject(sync)
            .studyToneColorScheme()
        }
        .sheet(isPresented: $showURLImporter) {
            URLBookImportSheet(onImported: { title in
                importNotice = "已通过直链下载并导入《\(title)》"
            })
            .studyToneColorScheme()
        }
        .sheet(isPresented: $showComicImporter) {
            NavigationStack {
                Form {
                    Section("漫画章节名称") {
                        TextField("例如：第 01 话", text: $comicTitle)
                    }
                    Section("选择漫画图片（按勾选顺序排版）") {
                        PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 50, matching: .images) {
                            Label(selectedPhotos.isEmpty ? "从相册选择漫画页" : "已选 \(selectedPhotos.count) 页图片", systemImage: "photo.on.rectangle.angled")
                        }
                    }
                }
                .navigationTitle("导入漫画图集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showComicImporter = false } }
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
        .fullScreenCover(item: $readingBook) { book in LocalEbookReaderView(item: book) }
        .fullScreenCover(item: $readingComic) { comic in LocalComicStripReaderView(item: comic) }
        .fullScreenCover(item: $readingPDF) { pdf in LocalPDFReaderView(item: pdf) }
    }

    private func importActionBtn(icon: String, title: String, sub: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.light()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(primary ? .white : DS.Palette.accent)
                    .frame(width: 30, height: 30)
                    .background(primary ? Color.white.opacity(0.18) : DS.Palette.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(primary ? .white : DS.Palette.text1)
                        .lineLimit(1)
                    Text(sub)
                        .font(.system(size: 9.5))
                        .foregroundStyle(primary ? Color.white.opacity(0.8) : DS.Palette.text4)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(primary ? DS.Palette.accent : DS.Palette.card)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(primary ? DS.Palette.accentBright.opacity(0.5) : DS.Palette.separator, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func shelfCard(_ item: LocalShelfItem) -> some View {
        Button {
            DSHaptics.light()
            switch item.kind {
            case .comic: readingComic = item
            case .pdf:   readingPDF = item
            case .ebook: readingBook = item
            }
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
                        Image(systemName: item.kind == .pdf ? "doc.richtext.fill" : (item.kind == .comic ? "photo.stack.fill" : "book.closed.fill"))
                            .font(.system(size: 32))
                            .foregroundStyle(DS.Palette.accent.opacity(0.68))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    HStack(spacing: 4) {
                        Text(item.kind == .comic ? "\(item.fileNames.count)P" : (item.kind == .pdf ? "PDF" : "\(Int(item.progress * 100))%"))
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.black.opacity(0.68))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        if let tag = item.sourceTag, !tag.isEmpty {
                            Text(tag)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(DS.Palette.brass)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.black.opacity(0.68))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(6)
                }

                Text(item.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack {
                    Text(item.kind == .comic ? "漫画" : (item.kind == .pdf ? "PDF 书籍" : "电子书"))
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Button { shelf.delete(id: item.id) } label: {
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

// MARK: - 内置云盘 & 电脑推送一键拉取面板

private struct CloudDriveBookImportSheet: View {
    let onImported: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: SyncEngine
    @State private var files: [DriveFile] = []
    @State private var service: DriveService? = nil
    @State private var loading = true
    @State private var errorMsg: String? = nil
    @State private var downloadingID: String? = nil

    private let supportedExts: Set<String> = ["txt", "md", "pdf", "epub", "zip", "cbz", "jpg", "jpeg", "png", "webp"]

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView("正在连接共享云盘与电脑推送队列...")
                } else if let err = errorMsg {
                    Text(err).foregroundStyle(DS.Palette.danger)
                } else if files.isEmpty {
                    Text("云盘中暂无可导入的电子书/漫画/压缩包。你可以在电脑端 StudyHelper「书架/推手机」中一键推送 .zip/.cbz/.epub/.pdf/.txt 到手机！")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                } else {
                    ForEach(files) { f in
                        let isPush = f.name.contains("[推送]")
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    if isPush {
                                        Text("电脑推送")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                                            .background(DS.Palette.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                    }
                                    Text(f.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                Text(ByteCountFormatter.string(fromByteCount: f.size, countStyle: .file))
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Spacer()
                            if downloadingID == f.id {
                                ProgressView()
                            } else {
                                Button("导入书架") {
                                    Task { await pull(f) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(DS.Palette.accent)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .navigationTitle("内置云盘 & 电脑推送")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .task { await loadCloudFiles() }
    }

    private func loadCloudFiles() async {
        loading = true
        errorMsg = nil
        guard let ep = await sync.examEndpoint() else {
            errorMsg = "未连接到学习服务端，请先在「设置」中确认服务端地址与登录状态。"
            loading = false
            return
        }
        let svc = DriveService(baseURL: ep.baseURL, user: ep.user, token: ep.token)
        self.service = svc
        do {
            let res = try await svc.list(folder: nil)
            files = res.files
                .filter { f in
                    let ext = (f.name as NSString).pathExtension.lowercased()
                    return supportedExts.contains(ext)
                }
                .sorted { a, b in
                    let ap = a.name.contains("[推送]"), bp = b.name.contains("[推送]")
                    if ap != bp { return ap }
                    return a.id > b.id
                }
        } catch {
            errorMsg = "云盘读取失败：\(error.localizedDescription)"
        }
        loading = false
    }

    private func pull(_ file: DriveFile) async {
        guard let service else { return }
        downloadingID = file.id
        do {
            let localURL = try await service.download(id: file.id, name: file.name)
            let tag = file.name.contains("[推送]") ? "电脑推送" : "内置云盘"
            let item = try BookshelfComicsStore.shared.importAnyFile(from: localURL, customTitle: (file.name as NSString).deletingPathExtension, sourceTag: tag)
            onImported(item.title)
            dismiss()
        } catch {
            errorMsg = "导入失败：\(error.localizedDescription)"
        }
        downloadingID = nil
    }
}

// MARK: - 其他云盘 / 直链 URL 下载导入

private struct URLBookImportSheet: View {
    let onImported: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var customName = ""
    @State private var busy = false
    @State private var errText: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("文件直链地址（支持 ZIP / CBZ / EPUB / PDF / TXT）") {
                    TextField("https://...", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("自定义书名（可选）", text: $customName)
                }
                if let errText {
                    Text(errText).foregroundStyle(DS.Palette.danger).font(.caption)
                }
                Section {
                    Button {
                        Task { await downloadAndImport() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("下载并自动解压入书架").bold() }
                            Spacer()
                        }
                    }
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("直链下载导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }

    private func downloadAndImport() async {
        let clean = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: clean) else {
            errText = "请输入有效的 http / https 链接"
            return
        }
        busy = true
        errText = nil
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let ext = url.pathExtension.isEmpty ? "txt" : url.pathExtension.lowercased()
            let title = customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? url.deletingPathExtension().lastPathComponent
                : customName.trimmingCharacters(in: .whitespacesAndNewlines)
            let item = try BookshelfComicsStore.shared.importRawData(data, fileExt: ext, title: title.isEmpty ? "网络书目" : title, sourceTag: "直链")
            onImported(item.title)
            dismiss()
        } catch {
            errText = "下载或解压失败：\(error.localizedDescription)"
        }
        busy = false
    }
}

// MARK: - 护眼电子书 / 条漫 / PDF 阅读器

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
                    Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold)) }
                    Text(item.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Spacer()
                    HStack(spacing: 10) {
                        Button("A-") { fontSize = max(13, fontSize - 1) }
                        Button("A+") { fontSize = min(26, fontSize + 1) }
                        Menu {
                            ForEach(DriveReaderTheme.allCases) { t in Button(t.title) { theme = t } }
                        } label: { Image(systemName: "paintpalette") }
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
                            Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: .infinity)
                        }
                    }
                }
                .scaleEffect(zoom)
                .gesture(MagnificationGesture().onChanged { val in zoom = min(2.5, max(1.0, val)) })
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
        .onAppear { BookshelfComicsStore.shared.updateProgress(id: item.id, progress: 1.0) }
    }
}

private struct LocalPDFReaderView: View {
    let item: LocalShelfItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PDFKitRepresentedView(url: BookshelfComicsStore.shared.fileURL(for: item.fileNames.first ?? ""))
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(item.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
                }
        }
        .onAppear { BookshelfComicsStore.shared.updateProgress(id: item.id, progress: 1.0) }
    }
}

private struct PDFKitRepresentedView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
