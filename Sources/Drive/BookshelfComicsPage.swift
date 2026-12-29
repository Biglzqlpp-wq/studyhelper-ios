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

            let allImgEntries = entries.filter { e in
                let pe = (e.name as NSString).pathExtension.lowercased()
                return imageExts.contains(pe)
            }
            // 过滤 EPUB 中极小装饰图标（< 6KB），避免误把纯文字小说里的图标当漫画
            let substantialImgs = allImgEntries.filter { $0.data.count >= 6 * 1024 }
            let imgEntries = substantialImgs.isEmpty ? allImgEntries : substantialImgs

            let textEntries = entries.filter { e in
                let pe = (e.name as NSString).pathExtension.lowercased()
                let base = (e.name as NSString).lastPathComponent.lowercased()
                return textExts.contains(pe) && base != "nav.xhtml" && base != "toc.xhtml" && base != "toc.ncx"
            }

            // 预解析文本长度 + 提取 HTML/XHTML 中的图片引用顺序（修复固定版面漫画 EPUB 识别与排序）
            var combined: [String] = []
            var referencedImgOrder: [String] = []
            var totalTextChars = 0
            for ent in textEntries {
                let pe = (ent.name as NSString).pathExtension.lowercased()
                let rawStr = decodeText(ent.data)
                if pe == "html" || pe == "xhtml" || pe == "htm" {
                    let srcs = Self.extractImageSrcs(from: rawStr)
                    for src in srcs {
                        let base = ((src as NSString).lastPathComponent.removingPercentEncoding ?? (src as NSString).lastPathComponent).lowercased()
                        if !base.isEmpty && !referencedImgOrder.contains(base) {
                            referencedImgOrder.append(base)
                        }
                    }
                    let clean = MiniZipReader.stripHTML(rawStr)
                    if !clean.isEmpty {
                        combined.append(clean)
                        let nonSpace = clean.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.decimalDigits.contains($0) }
                        totalTextChars += nonSpace.count
                    }
                } else {
                    let clean = rawStr.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        combined.append(clean)
                        totalTextChars += clean.count
                    }
                }
            }

            // 智能判定：ZIP/CBZ 有图即漫画；EPUB 当有效大图 >= 4 且人均正文极少（典型漫画/画集 EPUB）自动识别为漫画！
            let isComicEPUB: Bool = {
                guard ext == "epub", !imgEntries.isEmpty else { return false }
                let imgCount = imgEntries.count
                let avgCharsPerImg = totalTextChars / max(1, imgCount)
                if imgCount >= 4 && (totalTextChars < 600 || avgCharsPerImg < 120) { return true }
                if imgCount >= 12 && avgCharsPerImg < 200 { return true }
                return false
            }()

            if (ext != "epub" && !imgEntries.isEmpty) || isComicEPUB {
                // 优先按 EPUB XHTML 内引用顺序排序，未引用的大图按自然数字序追加
                let orderedImgs: [MiniZipReader.Entry]
                if !referencedImgOrder.isEmpty {
                    var used = Set<String>()
                    var byBase: [String: [MiniZipReader.Entry]] = [:]
                    for im in imgEntries {
                        let b = (im.name as NSString).lastPathComponent.lowercased()
                        byBase[b, default: []].append(im)
                    }
                    var ordered: [MiniZipReader.Entry] = []
                    for ref in referencedImgOrder {
                        if let list = byBase[ref] {
                            for im in list where used.insert(im.name).inserted {
                                ordered.append(im)
                            }
                        }
                    }
                    for im in imgEntries where used.insert(im.name).inserted {
                        ordered.append(im)
                    }
                    orderedImgs = ordered
                } else {
                    orderedImgs = imgEntries
                }

                var saved: [String] = []
                let prefix = "zipcomic-\(UUID().uuidString.prefix(6))"
                for (idx, ent) in orderedImgs.prefix(2000).enumerated() {
                    let pe = (ent.name as NSString).pathExtension.lowercased()
                    let fn = "\(prefix)-\(String(format: "%04d", idx)).\(pe.isEmpty ? "jpg" : pe)"
                    try ent.data.write(to: shelfDir.appendingPathComponent(fn), options: .atomic)
                    saved.append(fn)
                }
                let item = LocalShelfItem(id: UUID().uuidString, title: title, kind: .comic, fileNames: saved, progress: 0, addedAt: Date(), sourceTag: ext == "epub" ? "\(sourceTag)·EPUB漫画" : "\(sourceTag)·压缩包")
                items.insert(item, at: 0)
                save()
                return item
            } else if !combined.isEmpty {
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

    /// 从 EPUB 的 HTML/XHTML 提取 <img src> 与 SVG <image xlink:href / href> 图片引用顺序
    private static func extractImageSrcs(from html: String) -> [String] {
        let pattern = #"(?:<img[^>]+src|<image[^>]+(?:xlink:href|href))\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard m.numberOfRanges > 1 else { return nil }
            let r = m.range(at: 1)
            return r.location != NSNotFound ? ns.substring(with: r) : nil
        }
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
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("LIBRARY & COMICS · 静谧阅读馆")
                    .font(DS.Typography.tag)
                    .foregroundStyle(isDay ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                Text("电子书书架 · 护眼阅读 / PDF / 压缩包条漫")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                Text("支持本地/iCloud/百度阿里云盘文件、内置云盘与电脑推送")
                    .font(DS.Typography.micro)
                    .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.76))
            }
            .padding(DS.Spacing.md)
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
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: DS.Layout.control, style: .continuous).stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1).allowsHitTesting(false) }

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
            LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Spacing.md), GridItem(.flexible(), spacing: DS.Spacing.md)], spacing: DS.Spacing.md) {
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
            HStack(spacing: DS.Spacing.sm) {
                Image(systemName: icon)
                    .font(DS.Typography.reading.weight(.bold))
                    .foregroundStyle(primary ? .white : DS.Palette.accent)
                    .frame(width: 30, height: 30)
                    .background(primary ? Color.white.opacity(0.18) : DS.Palette.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(DS.Typography.small.weight(.bold))
                        .foregroundStyle(primary ? .white : DS.Palette.text1)
                        .lineLimit(1)
                    Text(sub)
                        .font(DS.Typography.micro)
                        .foregroundStyle(primary ? Color.white.opacity(0.8) : DS.Palette.text4)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(DS.Spacing.sm)
            .background(primary ? DS.Palette.accent : DS.Palette.card)
            .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(primary ? DS.Palette.accentBright.opacity(0.5) : DS.Palette.separator, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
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
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: DS.Layout.control)
                        .fill(LinearGradient(colors: [DS.Palette.card3, DS.Palette.raised], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 112)
                    if item.kind == .comic, let fn = item.fileNames.first,
                       let img = UIImage(contentsOfFile: shelf.fileURL(for: fn).path) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 112)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    } else {
                        Image(systemName: item.kind == .pdf ? "doc.richtext.fill" : (item.kind == .comic ? "photo.stack.fill" : "book.closed.fill"))
                            .font(DS.Typography.feature)
                            .foregroundStyle(DS.Palette.accent.opacity(0.68))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    HStack(spacing: DS.Spacing.xs) {
                        Text(item.kind == .comic ? "\(item.fileNames.count)P" : (item.kind == .pdf ? "PDF" : "\(Int(item.progress * 100))%"))
                            .font(DS.Typography.micro.monospaced().weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xxs)
                            .background(Color.black.opacity(0.68))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                        if let tag = item.sourceTag, !tag.isEmpty {
                            Text(tag)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(DS.Palette.brass)
                                .padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
                                .background(Color.black.opacity(0.68))
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                        }
                    }
                    .padding(DS.Spacing.tight)
                }

                Text(item.title)
                    .font(DS.Typography.caption.weight(.bold))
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
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.danger.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(DS.Spacing.control)
            .background(DS.Palette.card)
            .overlay(RoundedRectangle(cornerRadius: DS.Layout.control).stroke(DS.Palette.separator, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 内置云盘 & 电脑推送一键拉取面板

private struct CloudDriveBookImportSheet: View {
    let onImported: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var archive: LocalStore
    @State private var session = UUID()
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
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                HStack(spacing: DS.Spacing.xs) {
                                    if isPush {
                                        Text("电脑推送")
                                            .font(DS.Typography.micro.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, 1.5)
                                            .background(DS.Palette.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                                    }
                                    Text(f.name.replacingOccurrences(of: "[推送]", with: ""))
                                        .font(DS.Typography.caption.weight(.semibold))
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
            .navigationTitle("云盘与电脑推送")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("刷新") { Task { await loadCloudFiles() } }.disabled(loading || downloadingID != nil) } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .task { await loadCloudFiles() }
        .onChange(of: archive.spaceID) { _, _ in
            session = UUID()
            files = []
            service = nil
            dismiss()
        }
        .onDisappear { session = UUID() }
    }

    @MainActor
    private func loadCloudFiles() async {
        let owner = archive.spaceID
        let ticket = UUID()
        session = ticket
        loading = true
        errorMsg = nil
        service = nil
        files = []
        defer { if session == ticket { loading = false } }
        let endpoint = await sync.examEndpoint()
        guard !Task.isCancelled, session == ticket, archive.spaceID == owner else { return }
        guard let ep = endpoint, !ep.token.isEmpty, LocalStore.space(owner, matchesAccount: ep.user) else {
            errorMsg = "请在设置中连接当前学习账号，然后刷新书架。"
            return
        }
        let svc = DriveService(baseURL: ep.baseURL, user: ep.user, token: ep.token)
        self.service = svc
        do {
            let res = try await svc.list(folder: nil)
            guard !Task.isCancelled, session == ticket, archive.spaceID == owner else { return }
            files = res.files
                .filter { f in
                    let ext = (f.name as NSString).pathExtension.lowercased()
                    // Completion photos stay in the drive but are not books.
                    if f.name.hasPrefix("proof-"), f.name.hasSuffix(".jpg"),
                       CompletionPhoto.valid(String(f.name.dropFirst(6).dropLast(4))) { return false }
                    return supportedExts.contains(ext)
                }
                .sorted { a, b in
                    let ap = a.name.contains("[推送]"), bp = b.name.contains("[推送]")
                    if ap != bp { return ap }
                    return a.sortDate > b.sortDate
                }
        } catch {
            guard session == ticket, archive.spaceID == owner else { return }
            errorMsg = "云盘读取失败：\(DriveErrorText.describe(error))"
        }
    }

    @MainActor
    private func pull(_ file: DriveFile) async {
        guard let service, downloadingID == nil,
              archive.matchesAccount(service.user) else { return }
        let owner = archive.spaceID
        let ticket = session
        downloadingID = file.id
        defer { downloadingID = nil }
        do {
            let localURL = try await service.download(file)
            guard !Task.isCancelled, session == ticket, archive.spaceID == owner else { return }
            let tag = file.name.contains("[推送]") ? "电脑推送" : "内置云盘"
            let item = try BookshelfComicsStore.shared.importAnyFile(from: localURL, customTitle: (file.name as NSString).deletingPathExtension.replacingOccurrences(of: "[推送]", with: ""), sourceTag: tag)
            onImported(item.title)
            dismiss()
        } catch {
            guard session == ticket, archive.spaceID == owner else { return }
            errorMsg = "导入失败：\(DriveErrorText.describe(error))"
        }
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

// MARK: - 专业级电子书 / 漫画 / PDF 阅读器

private enum ReaderLineSpacingMode: String, CaseIterable, Identifiable {
    case compact = "紧凑"
    case comfort = "舒适"
    case loose = "宽松"
    var id: String { rawValue }
    var value: CGFloat {
        switch self {
        case .compact: return 5
        case .comfort: return 9
        case .loose: return 14
        }
    }
}

private struct EbookChapter: Identifiable {
    let id: Int
    let title: String
    let body: String
}

private struct LocalEbookReaderView: View {
    let item: LocalShelfItem
    @Environment(\.dismiss) private var dismiss
    @AppStorage("todayos.reader.theme.v2") private var themeRaw: String = DriveReaderTheme.night.rawValue
    @AppStorage("todayos.reader.fontSize.v2") private var fontSize: Double = 18
    @AppStorage("todayos.reader.lineSpacing.v2") private var spacingRaw: String = ReaderLineSpacingMode.comfort.rawValue

    @State private var chapters: [EbookChapter] = []
    @State private var chapterIndex: Int = 0
    @State private var showControls: Bool = true
    @State private var showTOC: Bool = false
    @State private var showSettingsPanel: Bool = false

    private var theme: DriveReaderTheme {
        DriveReaderTheme(rawValue: themeRaw) ?? .night
    }
    private var spacingMode: ReaderLineSpacingMode {
        ReaderLineSpacingMode(rawValue: spacingRaw) ?? .comfort
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            ScrollViewReader { proxy in
                chapterContentView(proxy: proxy)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls.toggle()
                            if !showControls { showSettingsPanel = false }
                        }
                    }
                    .overlay(alignment: .top) {
                        if showControls {
                            readerTopBar
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if showControls {
                            readerBottomBar(proxy: proxy)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .sheet(isPresented: $showTOC) {
                        tocSheetView(proxy: proxy)
                    }
            }
        }
        .statusBarHidden(!showControls)
        .onAppear {
            let raw = BookshelfComicsStore.shared.readText(for: item)
            let parsed = Self.splitChapters(from: raw, fallbackTitle: item.title)
            chapters = parsed
            if parsed.count > 1 && item.progress > 0 {
                let restored = Int(round(item.progress * Double(parsed.count - 1)))
                chapterIndex = min(parsed.count - 1, max(0, restored))
            } else {
                chapterIndex = 0
            }
            saveChapterProgress()
        }
    }

    private func chapterContentView(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Color.clear.frame(height: 1).id("chapterTop")

                if chapters.indices.contains(chapterIndex) {
                    let ch = chapters[chapterIndex]
                    Text(ch.title)
                        .font(.system(size: CGFloat(fontSize) + 3, weight: .bold, design: .serif))
                        .foregroundStyle(theme.textColor)
                        .padding(.top, DS.Spacing.md)

                    Text(ch.body)
                        .font(.system(size: CGFloat(fontSize), design: .serif))
                        .foregroundStyle(theme.textColor)
                        .lineSpacing(spacingMode.value)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)

                    HStack(spacing: DS.Spacing.md) {
                        Button {
                            if chapterIndex > 0 { switchChapter(to: chapterIndex - 1, proxy: proxy) }
                        } label: {
                            Text("上一章")
                                .font(DS.Typography.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(theme.textColor.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                        .disabled(chapterIndex == 0)

                        Button {
                            if chapterIndex + 1 < chapters.count { switchChapter(to: chapterIndex + 1, proxy: proxy) }
                        } label: {
                            Text(chapterIndex + 1 < chapters.count ? "下一章" : "已是末章")
                                .font(DS.Typography.caption.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(DS.Palette.accent.opacity(chapterIndex + 1 < chapters.count ? 0.18 : 0.06))
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                        .disabled(chapterIndex + 1 >= chapters.count)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.textColor)
                    .padding(.top, DS.Spacing.lg)
                    .padding(.bottom, 84)
                } else {
                    ProgressView("正在整理章节…")
                        .tint(theme.textColor)
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(.horizontal, DS.Layout.section)
            .padding(.top, 52)
        }
    }

    private var readerTopBar: some View {
        let pct = Int(round(Double(chapterIndex + 1) / Double(max(1, chapters.count)) * 100))
        return HStack(spacing: DS.Spacing.control) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(DS.Typography.reading.weight(.bold))
                    .frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(DS.Typography.caption.weight(.bold))
                    .lineLimit(1)
                Text(chapters.isEmpty ? "加载中" : "第 \(chapterIndex + 1) / \(chapters.count) 章 · \(pct)%")
                    .font(DS.Typography.micro.monospaced())
                    .opacity(0.68)
            }
            Spacer()
            Button { showTOC = true } label: {
                Image(systemName: "list.bullet")
                    .font(DS.Typography.body.weight(.semibold))
                    .frame(width: 34, height: 34)
            }
        }
        .foregroundStyle(theme.textColor)
        .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.sm)
        .background(theme.background.opacity(0.96))
        .overlay(alignment: .bottom) { Divider().opacity(0.25) }
    }

    private var readerSettingsPanel: some View {
        VStack(spacing: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.control) {
                Text("字号 \(Int(fontSize))").font(DS.Typography.small.weight(.semibold)).frame(width: 54, alignment: .leading)
                Slider(value: $fontSize, in: 14...28, step: 1).tint(DS.Palette.accent)
            }
            HStack(spacing: DS.Spacing.sm) {
                Text("行距").font(DS.Typography.small.weight(.semibold)).frame(width: 54, alignment: .leading)
                ForEach(ReaderLineSpacingMode.allCases) { m in
                    Button(m.rawValue) { spacingRaw = m.rawValue }
                        .font(.system(size: 12, weight: spacingMode == m ? .bold : .medium))
                        .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.tight)
                        .background(spacingMode == m ? DS.Palette.accent : theme.textColor.opacity(0.10))
                        .foregroundStyle(spacingMode == m ? .white : theme.textColor)
                        .clipShape(Capsule())
                }
                Spacer()
            }
            HStack(spacing: DS.Spacing.sm) {
                Text("主题").font(DS.Typography.small.weight(.semibold)).frame(width: 54, alignment: .leading)
                ForEach(DriveReaderTheme.allCases) { t in
                    Button(t.title) { themeRaw = t.rawValue }
                        .font(.system(size: 11.5, weight: theme == t ? .bold : .medium))
                        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                        .background(t.background)
                        .foregroundStyle(t.textColor)
                        .overlay(Capsule().stroke(theme == t ? DS.Palette.accent : theme.textColor.opacity(0.25), lineWidth: theme == t ? 1.8 : 0.8))
                        .clipShape(Capsule())
                }
                Spacer()
            }
        }
        .padding(DS.Spacing.md)
        .background(theme.background.opacity(0.98))
        .overlay(RoundedRectangle(cornerRadius: DS.Layout.inset).stroke(theme.textColor.opacity(0.14), lineWidth: 0.8))
        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.inset))
    }

    private func readerBottomBar(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: DS.Spacing.control) {
            if showSettingsPanel {
                readerSettingsPanel
            }
            if chapters.count > 1 {
                HStack(spacing: DS.Spacing.control) {
                    Button {
                        if chapterIndex > 0 { switchChapter(to: chapterIndex - 1, proxy: proxy) }
                    } label: { Image(systemName: "chevron.left").frame(width: 28, height: 28) }
                    .disabled(chapterIndex == 0)

                    Slider(
                        value: Binding(
                            get: { Double(chapterIndex) },
                            set: { switchChapter(to: Int($0.rounded()), proxy: proxy) }
                        ),
                        in: 0...Double(max(1, chapters.count - 1)),
                        step: 1
                    )
                    .tint(DS.Palette.accent)

                    Button {
                        if chapterIndex + 1 < chapters.count { switchChapter(to: chapterIndex + 1, proxy: proxy) }
                    } label: { Image(systemName: "chevron.right").frame(width: 28, height: 28) }
                    .disabled(chapterIndex + 1 >= chapters.count)
                }
            }
            HStack {
                Button { showTOC = true } label: { Label("目录", systemImage: "list.bullet").font(DS.Typography.small.weight(.semibold)) }
                Spacer()
                Button { withAnimation(.easeInOut(duration: 0.18)) { showSettingsPanel.toggle() } } label: {
                    Label("排版与护眼", systemImage: "textformat.size").font(DS.Typography.small.weight(.semibold))
                }
                Spacer()
                Button {
                    themeRaw = (theme == .night ? DriveReaderTheme.parchment.rawValue : DriveReaderTheme.night.rawValue)
                } label: {
                    Label(theme == .night ? "日间" : "夜间", systemImage: theme == .night ? "sun.max.fill" : "moon.fill")
                        .font(DS.Typography.small.weight(.semibold))
                }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(theme.textColor)
        .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.md)
        .background(theme.background.opacity(0.96))
        .overlay(alignment: .top) { Divider().opacity(0.25) }
    }

    private func tocSheetView(proxy: ScrollViewProxy) -> some View {
        NavigationStack {
            List(chapters) { ch in
                Button {
                    showTOC = false
                    switchChapter(to: ch.id, proxy: proxy)
                } label: {
                    HStack {
                        Text(ch.title)
                            .font(.system(size: 14, weight: ch.id == chapterIndex ? .bold : .regular))
                            .foregroundStyle(ch.id == chapterIndex ? DS.Palette.accent : DS.Palette.text1)
                        Spacer()
                        if ch.id == chapterIndex {
                            Image(systemName: "checkmark").foregroundStyle(DS.Palette.accent)
                        }
                    }
                }
            }
            .navigationTitle("目录（\(chapters.count) 章）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { showTOC = false } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func switchChapter(to idx: Int, proxy: ScrollViewProxy) {
        guard chapters.indices.contains(idx) else { return }
        chapterIndex = idx
        saveChapterProgress()
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo("chapterTop", anchor: .top)
        }
    }

    private func saveChapterProgress() {
        let p = chapters.count <= 1 ? 1.0 : Double(chapterIndex) / Double(max(1, chapters.count - 1))
        BookshelfComicsStore.shared.updateProgress(id: item.id, progress: max(0.01, p))
    }

    private static func splitChapters(from text: String, fallbackTitle: String) -> [EbookChapter] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return [EbookChapter(id: 0, title: fallbackTitle, body: "（此文件暂无可显示的文本内容）")]
        }
        // 1. 优先按 EPUB 章节分隔符切分
        if trimmed.contains("────────────") {
            let parts = trimmed.components(separatedBy: "────────────")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if parts.count > 1 {
                return parts.enumerated().map { idx, part in
                    let firstLine = part.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? "第 \(idx + 1) 节"
                    let title = firstLine.count <= 32 ? firstLine : "第 \(idx + 1) 节"
                    return EbookChapter(id: idx, title: title, body: part)
                }
            }
        }
        // 2. 按常见中文章节标题切分（第X章 / 第X回 / Chapter X）
        let lines = trimmed.components(separatedBy: .newlines)
        let chapterRegex = try? NSRegularExpression(pattern: #"^\s*(第[零一二三四五六七八九十百千万0-9]+[章节回卷集部篇]|Chapter\s+[0-9]+)"#, options: [.caseInsensitive])
        var buckets: [(String, [String])] = []
        var curTitle = fallbackTitle
        var curLines: [String] = []
        for ln in lines {
            let ns = ln as NSString
            if ln.count <= 42, let m = chapterRegex?.firstMatch(in: ln, range: NSRange(location: 0, length: ns.length)), m.range.location != NSNotFound {
                if !curLines.isEmpty {
                    buckets.append((curTitle, curLines))
                    curLines = []
                }
                curTitle = ln.trimmingCharacters(in: .whitespaces)
            } else {
                curLines.append(ln)
            }
        }
        if !curLines.isEmpty { buckets.append((curTitle, curLines)) }
        if buckets.count > 1 {
            return buckets.enumerated().map { i, b in
                EbookChapter(id: i, title: b.0, body: b.1.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        // 3. 无显式章节的超长文本，每 4000 字自动分段防单 Text 卡顿
        if trimmed.count > 4500 {
            var res: [EbookChapter] = []
            var idx = trimmed.startIndex
            var partNo = 1
            while idx < trimmed.endIndex {
                let end = trimmed.index(idx, offsetBy: 4000, limitedBy: trimmed.endIndex) ?? trimmed.endIndex
                res.append(EbookChapter(id: partNo - 1, title: "\(fallbackTitle) · 第 \(partNo) 段", body: String(trimmed[idx..<end])))
                idx = end
                partNo += 1
            }
            return res
        }
        return [EbookChapter(id: 0, title: fallbackTitle, body: trimmed)]
    }
}

private enum ComicReadDirection: String, CaseIterable, Identifiable {
    case webtoon = "条漫竖滑"
    case pagedLTR = "左右翻页"
    case pagedRTL = "日漫右翻"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .webtoon: return "arrow.up.and.down.text.horizontal"
        case .pagedLTR: return "book.pages"
        case .pagedRTL: return "arrow.left.to.line"
        }
    }
}

private final class ComicImageMemoryCache {
    static let shared = ComicImageMemoryCache()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 24
        return c
    }()
    func image(at path: String) -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        guard let img = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }
}

/// 基于 UIScrollView 的专业可缩放漫画单页（支持双指 1x~4x 缩放、双击 2.2x 放大/还原、自由拖拽分镜、单击透传）
private struct ZoomableComicPageView: UIViewRepresentable {
    let imagePath: String
    let onSingleTap: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSingleTap: onSingleTap) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.backgroundColor = .black
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 4.0
        scroll.bouncesZoom = true
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.delegate = context.coordinator

        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        iv.backgroundColor = .black
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        iv.frame = scroll.bounds
        scroll.addSubview(iv)
        context.coordinator.imageView = iv
        context.coordinator.scrollView = scroll

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)

        iv.image = ComicImageMemoryCache.shared.image(at: imagePath)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        if context.coordinator.currentPath != imagePath {
            context.coordinator.currentPath = imagePath
            scroll.setZoomScale(1.0, animated: false)
            context.coordinator.imageView?.image = ComicImageMemoryCache.shared.image(at: imagePath)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var onSingleTap: (CGFloat) -> Void
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        var currentPath: String = ""

        init(onSingleTap: @escaping (CGFloat) -> Void) { self.onSingleTap = onSingleTap }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func handleSingleTap(_ g: UITapGestureRecognizer) {
            guard let sv = scrollView, sv.bounds.width > 0 else { return }
            let ratio = g.location(in: sv).x / sv.bounds.width
            onSingleTap(ratio)
        }

        @objc func handleDoubleTap(_ g: UITapGestureRecognizer) {
            guard let sv = scrollView else { return }
            if sv.zoomScale > 1.1 {
                sv.setZoomScale(1.0, animated: true)
            } else {
                let pt = g.location(in: imageView)
                let w = sv.bounds.width / 2.2
                let h = sv.bounds.height / 2.2
                sv.zoom(to: CGRect(x: pt.x - w / 2, y: pt.y - h / 2, width: w, height: h), animated: true)
            }
        }
    }
}

private struct LocalComicStripReaderView: View {
    let item: LocalShelfItem
    @Environment(\.dismiss) private var dismiss
    @AppStorage("todayos.comic.direction.v2") private var directionRaw: String = ComicReadDirection.webtoon.rawValue
    @State private var currentPage: Int = 0
    @State private var showChrome: Bool = true
    @State private var webtoonJumpID: Int? = nil

    private var direction: ComicReadDirection {
        ComicReadDirection(rawValue: directionRaw) ?? .webtoon
    }
    private var totalPages: Int { max(1, item.fileNames.count) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if direction == .webtoon {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(item.fileNames.enumerated()), id: \.offset) { idx, fn in
                                let path = BookshelfComicsStore.shared.fileURL(for: fn).path
                                Group {
                                    if let img = ComicImageMemoryCache.shared.image(at: path) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxWidth: .infinity)
                                    } else {
                                        Color.black.frame(height: 360)
                                    }
                                }
                                .id(idx)
                                .onAppear {
                                    currentPage = idx
                                    persistProgress(page: idx)
                                }
                            }
                        }
                    }
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) { showChrome.toggle() }
                    }
                    .onAppear {
                        let start = restoredPageIndex()
                        currentPage = start
                        if start > 0 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                proxy.scrollTo(start, anchor: .top)
                            }
                        }
                    }
                    .onChange(of: webtoonJumpID) { _, target in
                        guard let target else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                        webtoonJumpID = nil
                    }
                }
            } else {
                TabView(selection: $currentPage) {
                    ForEach(Array(item.fileNames.enumerated()), id: \.offset) { idx, fn in
                        let path = BookshelfComicsStore.shared.fileURL(for: fn).path
                        ZoomableComicPageView(imagePath: path) { xRatio in
                            handlePagedTap(xRatio: xRatio)
                        }
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .environment(\.layoutDirection, direction == .pagedRTL ? .rightToLeft : .leftToRight)
                .ignoresSafeArea()
                .onAppear {
                    currentPage = restoredPageIndex()
                }
                .onChange(of: currentPage) { _, newPage in
                    persistProgress(page: newPage)
                }
            }

            // 顶部悬浮栏（单击屏幕中央可隐藏）
            VStack {
                if showChrome {
                    HStack(spacing: DS.Spacing.control) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(DS.Typography.body.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.68))
                                .clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(currentPage + 1) / \(totalPages) 页 · \(direction.rawValue)")
                                .font(DS.Typography.micro.monospaced())
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                        Spacer()
                        Menu {
                            ForEach(ComicReadDirection.allCases) { d in
                                Button {
                                    directionRaw = d.rawValue
                                } label: {
                                    Label(d.rawValue, systemImage: direction == d ? "checkmark" : d.icon)
                                }
                            }
                        } label: {
                            Label(direction.rawValue, systemImage: direction.icon)
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                .background(Color.black.opacity(0.68))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.control)
                    .background(LinearGradient(colors: [Color.black.opacity(0.82), .clear], startPoint: .top, endPoint: .bottom))
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()

                // 底部进度滑块与快捷翻页栏
                if showChrome {
                    VStack(spacing: DS.Spacing.sm) {
                        if totalPages > 1 {
                            HStack(spacing: DS.Spacing.control) {
                                Button { jumpToPage(currentPage - 1) } label: {
                                    Image(systemName: "chevron.left").font(DS.Typography.caption.weight(.bold)).frame(width: 30, height: 30)
                                }
                                .disabled(currentPage <= 0)

                                Slider(
                                    value: Binding(
                                        get: { Double(currentPage) },
                                        set: { jumpToPage(Int($0.rounded())) }
                                    ),
                                    in: 0...Double(max(1, totalPages - 1)),
                                    step: 1
                                )
                                .tint(DS.Palette.brass)

                                Button { jumpToPage(currentPage + 1) } label: {
                                    Image(systemName: "chevron.right").font(DS.Typography.caption.weight(.bold)).frame(width: 30, height: 30)
                                }
                                .disabled(currentPage >= totalPages - 1)
                            }
                        }
                        HStack {
                            Text(direction == .webtoon ? "单击显隐菜单 · 竖向无接缝滚屏" : "点左右边缘翻页 · 双击放大 · 捏合缩放")
                                .font(DS.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.72))
                            Spacer()
                            Text("\(Int(round(Double(currentPage + 1) / Double(totalPages) * 100)))%")
                                .font(DS.Typography.small.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Layout.gutter).padding(.vertical, DS.Spacing.md)
                    .background(Color.black.opacity(0.84))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .statusBarHidden(!showChrome)
    }

    private func restoredPageIndex() -> Int {
        guard item.fileNames.count > 1, item.progress > 0 else { return 0 }
        return min(item.fileNames.count - 1, max(0, Int(round(item.progress * Double(item.fileNames.count - 1)))))
    }

    private func persistProgress(page: Int) {
        let p = totalPages <= 1 ? 1.0 : Double(page) / Double(max(1, totalPages - 1))
        BookshelfComicsStore.shared.updateProgress(id: item.id, progress: max(0.01, p))
    }

    private func jumpToPage(_ target: Int) {
        let clamped = min(totalPages - 1, max(0, target))
        currentPage = clamped
        persistProgress(page: clamped)
        if direction == .webtoon {
            webtoonJumpID = clamped
        }
    }

    private func handlePagedTap(xRatio: CGFloat) {
        if xRatio < 0.26 {
            let delta = (direction == .pagedRTL) ? 1 : -1
            withAnimation(.easeOut(duration: 0.16)) { jumpToPage(currentPage + delta) }
        } else if xRatio > 0.74 {
            let delta = (direction == .pagedRTL) ? -1 : 1
            withAnimation(.easeOut(duration: 0.16)) { jumpToPage(currentPage + delta) }
        } else {
            withAnimation(.easeInOut(duration: 0.18)) { showChrome.toggle() }
        }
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
