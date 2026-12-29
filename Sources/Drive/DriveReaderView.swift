import SwiftUI
import UIKit

// MARK: - 阅读器入口参数

struct DriveReaderTarget: Identifiable {
    let title: String
    /// 进度键：普通文件用文件 id，分享页用 share:<sid>。
    let storageKey: String
    let fileID: String
    let service: DriveService

    var id: String { storageKey }
}

enum DriveReaderMode: String, CaseIterable, Identifiable, Equatable {
    case paging
    case scrolling

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paging: return "左右翻页"
        case .scrolling: return "上下滚动"
        }
    }
}

enum DriveReaderTheme: String, CaseIterable, Identifiable, Equatable {
    case paper, parchment, eyeCare, night, midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: return "纸白"
        case .parchment: return "羊皮"
        case .eyeCare: return "护眼"
        case .night: return "夜间"
        case .midnight: return "极夜"
        }
    }

    var isDark: Bool {
        self == .night || self == .midnight
    }

    var background: Color {
        switch self {
        case .paper: return Color(hex: 0xF7F4EC)
        case .parchment: return Color(hex: 0xE9DCC3)
        case .eyeCare: return Color(hex: 0xD9E6D2)
        case .night: return Color(hex: 0x1C1E22)
        case .midnight: return Color(hex: 0x050608)
        }
    }

    var textColor: Color {
        switch self {
        case .paper: return Color(hex: 0x2B2926)
        case .parchment: return Color(hex: 0x4A3A24)
        case .eyeCare: return Color(hex: 0x263024)
        case .night: return Color(hex: 0xC6C9CE)
        case .midnight: return Color(hex: 0x9AA0A8)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .paper: return Color(hex: 0x8A857B)
        case .parchment: return Color(hex: 0x8C7757)
        case .eyeCare: return Color(hex: 0x6E7A67)
        case .night: return Color(hex: 0x7A8088)
        case .midnight: return Color(hex: 0x5A6068)
        }
    }

    var uiTextColor: UIColor {
        switch self {
        case .paper: return UIColor(red: 0.169, green: 0.161, blue: 0.149, alpha: 1)
        case .parchment: return UIColor(red: 0.290, green: 0.227, blue: 0.141, alpha: 1)
        case .eyeCare: return UIColor(red: 0.149, green: 0.188, blue: 0.141, alpha: 1)
        case .night: return UIColor(red: 0.776, green: 0.788, blue: 0.808, alpha: 1)
        case .midnight: return UIColor(red: 0.604, green: 0.627, blue: 0.659, alpha: 1)
        }
    }
}

// MARK: - 章节

struct DriveChapter: Identifiable {
    let index: Int
    let title: String
    let start: Int
    let contentStart: Int
    var end: Int

    var id: Int { index }
}

enum DriveChapterParser {
    /// 行长度 ≤ 60 且命中这些开头，视为章节标题。
    private static let pattern = "^[ \\t　]*(第[0-9０-９一二三四五六七八九十百千万零〇两]+[章节回卷部篇集]|[Cc]hapter[ \\t]+[0-9]+|序章|楔子|引子|前言|序言|尾声|后记|番外|附录|终章)"

    static func parse(_ text: String) -> [DriveChapter] {
        guard !text.isEmpty, let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var chapters: [DriveChapter] = []
        var offset = 0
        for line in text.components(separatedBy: "\n") {
            let lineLength = (line as NSString).length
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLength = (trimmed as NSString).length
            if trimmedLength > 0, trimmedLength <= 60 {
                let range = NSRange(location: 0, length: trimmedLength)
                if regex.firstMatch(in: trimmed, options: [], range: range) != nil {
                    chapters.append(DriveChapter(index: chapters.count,
                                                 title: trimmed,
                                                 start: offset,
                                                 contentStart: offset + lineLength + 1,
                                                 end: offset + lineLength + 1))
                }
            }
            offset += lineLength + 1
        }

        let total = (text as NSString).length
        for index in chapters.indices {
            chapters[index].end = index + 1 < chapters.count ? chapters[index + 1].start : total
        }
        return chapters
    }
}

// MARK: - 排版与分页

enum DriveReaderTypography {
    static func attributed(text: String,
                           fontSize: Double,
                           lineSpacing: Double,
                           color: UIColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(max(1.0, lineSpacing))
        paragraph.paragraphSpacing = CGFloat(fontSize * 0.55)
        paragraph.lineBreakMode = .byWordWrapping
        let serif = UIFont(name: "Songti SC", size: CGFloat(fontSize))
            ?? UIFont(name: "STSongti-SC-Regular", size: CGFloat(fontSize))
            ?? UIFont.systemFont(ofSize: CGFloat(fontSize))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: serif,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        return NSAttributedString(string: text, attributes: attributes)
    }
}

enum DrivePaginator {
    /// 用 TextKit 按实际宽高分页：一页一个 NSTextContainer，
    /// 长段落由排版引擎自动续到下一页，不按字数硬切。
    static func paginate(_ attributed: NSAttributedString, size: CGSize) -> [NSRange] {
        guard size.width > 1, size.height > 1, attributed.length > 0 else { return [] }

        let storage = NSTextStorage(attributedString: attributed)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)

        var pages: [NSRange] = []
        var guardCount = 0
        while guardCount < 20000 {
            guardCount += 1
            let container = NSTextContainer(size: size)
            container.lineFragmentPadding = 0
            container.lineBreakMode = .byWordWrapping
            layout.addTextContainer(container)

            let glyphRange = layout.glyphRange(for: container)
            if glyphRange.length == 0 { break }
            let charRange = layout.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            if charRange.length > 0 {
                pages.append(charRange)
                // 以字符范围是否走到全文末尾为准，避免 numberOfGlyphs 尚未生成时提前结束。
                if NSMaxRange(charRange) >= attributed.length { break }
            } else {
                break
            }
        }
        return pages
    }
}

private struct DrivePageTextView: UIViewRepresentable {
    let text: String
    let fontSize: Double
    let lineSpacing: Double
    let color: UIColor

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.lineBreakMode = .byWordWrapping
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.attributedText = DriveReaderTypography.attributed(text: text,
                                                              fontSize: fontSize,
                                                              lineSpacing: lineSpacing,
                                                              color: color)
    }
}

// MARK: - 阅读页

/// 小说式阅读器：TextKit 分页 / 滚动两种模式，字号、行距、主题可调并持久化，
/// 按 storageKey 记住每本书的进度。
struct DriveReaderView: View {
    let target: DriveReaderTarget

    @Environment(\.dismiss) private var dismiss

    @AppStorage("fx.drive.reader.fontSize") private var fontSize: Double = 18
    @AppStorage("fx.drive.reader.lineSpacing") private var lineSpacing: Double = 1.8
    @AppStorage("fx.drive.reader.theme") private var themeRaw: String = DriveReaderTheme.paper.rawValue
    @AppStorage("fx.drive.reader.mode") private var modeRaw: String = DriveReaderMode.paging.rawValue

    @State private var text = ""
    @State private var truncated = false
    @State private var loading = true
    @State private var errorText: String?

    @State private var chapters: [DriveChapter] = []
    @State private var pages: [NSRange] = []
    @State private var pageIndex = 0
    @State private var currentOffset = 0

    @State private var showTOC = false
    @State private var showSettings = false
    @State private var jumpChapter: Int?
    @State private var didRestoreScroll = false
    @State private var restoredOffset = 0

    private var theme: DriveReaderTheme {
        DriveReaderTheme(rawValue: themeRaw) ?? .paper
    }

    private var mode: DriveReaderMode {
        DriveReaderMode(rawValue: modeRaw) ?? .paging
    }

    private var progressKey: String {
        "fx.drive.reader.pos." + target.storageKey
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                content
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .task { await load() }
        .onChange(of: currentOffset) { _, value in
            UserDefaults.standard.set(value, forKey: progressKey)
        }
        .onChange(of: modeRaw) { _, _ in
            restoredOffset = currentOffset
            didRestoreScroll = false
        }
        .onDisappear {
            UserDefaults.standard.set(currentOffset, forKey: progressKey)
        }
        .sheet(isPresented: $showTOC) {
            DriveTOCSheet(chapters: chapters,
                          currentOffset: currentOffset,
                          onSelect: selectChapter)
        }
        .sheet(isPresented: $showSettings) {
            DriveReaderSettingsSheet(fontSize: $fontSize,
                                     lineSpacing: $lineSpacing,
                                     themeRaw: $themeRaw,
                                     modeRaw: $modeRaw)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(DS.Typography.body.weight(.semibold))
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("返回")

            Text(target.title)
                .font(DS.Typography.caption.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 6)

            Button {
                showTOC = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(DS.Typography.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("目录")

            Button {
                showSettings = true
            } label: {
                Image(systemName: "textformat.size")
                    .font(DS.Typography.body.weight(.medium))
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("阅读设置")
        }
        .foregroundStyle(theme.textColor)
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.textColor.opacity(0.12))
                .frame(height: 1)
        }
    }

    // MARK: - 正文

    @ViewBuilder
    private var content: some View {
        if loading {
            VStack(spacing: DS.Spacing.md) {
                ProgressView().tint(theme.secondaryColor)
                Text("正在读取正文…")
                    .font(DS.Typography.small)
                    .foregroundStyle(theme.secondaryColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText {
            VStack(spacing: DS.Spacing.md) {
                Text(errorText)
                    .font(DS.Typography.small)
                    .foregroundStyle(theme.textColor)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                Button {
                    Task { await load() }
                } label: {
                    Text("重试")
                        .font(DS.Typography.small.weight(.semibold))
                        .padding(.horizontal, DS.Layout.gutter)
                        .padding(.vertical, DS.Spacing.sm)
                        .overlay(Rectangle().stroke(theme.textColor.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.textColor)
            }
            .padding(DS.Layout.section)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("这个文件没有可读的文本内容。")
                .font(DS.Typography.small)
                .foregroundStyle(theme.secondaryColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                if truncated {
                    Text("正文过长，服务端只返回了前一部分内容。")
                        .font(DS.Typography.micro)
                        .foregroundStyle(theme.secondaryColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.Layout.section)
                        .padding(.vertical, DS.Spacing.tight)
                }
                if mode == .paging {
                    pagingContent
                } else {
                    scrollingContent
                }
            }
        }
    }

    private var pagingContent: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack {
                    if pages.isEmpty {
                        ProgressView().tint(theme.secondaryColor)
                    } else {
                        DrivePageTextView(text: pageText(pageIndex),
                                          fontSize: fontSize,
                                          lineSpacing: lineSpacing,
                                          color: theme.uiTextColor)
                            .padding(.horizontal, DS.Layout.section)
                            .padding(.vertical, DS.Spacing.sm)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 30)
                        .onEnded { value in
                            if value.translation.width < -40 {
                                turnPage(1)
                            } else if value.translation.width > 40 {
                                turnPage(-1)
                            }
                        }
                )
                .task(id: paginationSignature(size: geo.size)) {
                    await rebuildPages(size: geo.size)
                }
            }

            pageFooter
        }
    }

    private var pageFooter: some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                turnPage(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 34, height: 30)
            }
            .disabled(pageIndex <= 0)
            .opacity(pageIndex <= 0 ? 0.3 : 1)

            Spacer()

            Text(footerText)
                .font(DS.Typography.micro.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer()

            Button {
                turnPage(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 34, height: 30)
            }
            .disabled(pages.isEmpty || pageIndex >= pages.count - 1)
            .opacity(pages.isEmpty || pageIndex >= pages.count - 1 ? 0.3 : 1)
        }
        .foregroundStyle(theme.secondaryColor)
        .padding(.horizontal, DS.Spacing.airy)
        .padding(.vertical, DS.Spacing.sm)
    }

    private var footerText: String {
        let page = pages.isEmpty ? 1 : min(pageIndex + 1, pages.count)
        let total = max(pages.count, 1)
        return "\(chapterTitle(forOffset: currentOffset)) · \(page)/\(total)"
    }

    private var scrollingContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if chapters.isEmpty {
                        Text(text)
                            .font(.system(size: fontSize, design: .serif))
                            .lineSpacing(max(0, fontSize * (lineSpacing - 1)))
                            .foregroundStyle(theme.textColor)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onAppear {
                                if !didRestoreScroll {
                                    didRestoreScroll = true
                                }
                            }
                    } else {
                        ForEach(chapters) { chapter in
                            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                                Text(chapter.title)
                                    .font(.system(size: fontSize + 3, weight: .bold, design: .serif))
                                    .foregroundStyle(theme.textColor)
                                Text(chapterBody(chapter))
                                    .font(.system(size: fontSize, design: .serif))
                                    .lineSpacing(max(0, fontSize * (lineSpacing - 1)))
                                    .foregroundStyle(theme.textColor)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(chapter.index)
                            .onAppear {
                                // 首次滚动定位前，避免最前面的章节把已保存的进度覆盖成 0。
                                if didRestoreScroll || chapter.start >= restoredOffset {
                                    currentOffset = chapter.start
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, DS.Layout.section)
                .padding(.vertical, DS.Spacing.lg)
            }
            .onAppear {
                guard !didRestoreScroll else { return }
                didRestoreScroll = true
                if let index = restoredChapterIndex {
                    DispatchQueue.main.async {
                        proxy.scrollTo(index, anchor: .top)
                    }
                }
            }
            .onChange(of: jumpChapter) { _, value in
                guard let value else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(value, anchor: .top)
                }
                jumpChapter = nil
            }
        }
    }

    // MARK: - 动作

    private var restoredChapterIndex: Int? {
        guard !chapters.isEmpty else { return nil }
        return chapters.last(where: { $0.start <= restoredOffset })?.index
    }

    private func paginationSignature(size: CGSize) -> String {
        "\(text.count)-\(Int(fontSize * 10))-\(Int(lineSpacing * 10))-\(Int(size.width))x\(Int(size.height))"
    }

    @MainActor
    private func rebuildPages(size: CGSize) async {
        guard !text.isEmpty else {
            pages = []
            return
        }
        let width = size.width - 48
        let height = size.height - 24
        guard width > 40, height > 40 else { return }

        await Task.yield()
        let attributed = DriveReaderTypography.attributed(text: text,
                                                          fontSize: fontSize,
                                                          lineSpacing: lineSpacing,
                                                          color: theme.uiTextColor)
        var result = DrivePaginator.paginate(attributed,
                                             size: CGSize(width: width, height: height))
        if result.isEmpty {
            result = [NSRange(location: 0, length: (text as NSString).length)]
        }
        pages = result
        pageIndex = pageIndex(forOffset: currentOffset)
    }

    private func pageIndex(forOffset offset: Int) -> Int {
        guard !pages.isEmpty else { return 0 }
        if let index = pages.firstIndex(where: { NSLocationInRange(offset, $0) }) {
            return index
        }
        if offset <= 0 { return 0 }
        return pages.lastIndex(where: { $0.location <= offset }) ?? 0
    }

    private func turnPage(_ delta: Int) {
        guard !pages.isEmpty else { return }
        let next = min(max(pageIndex + delta, 0), pages.count - 1)
        guard next != pageIndex else { return }
        pageIndex = next
        currentOffset = pages[next].location
    }

    private func pageText(_ index: Int) -> String {
        guard pages.indices.contains(index) else { return "" }
        let range = pages[index]
        let ns = text as NSString
        guard range.location >= 0, NSMaxRange(range) <= ns.length else { return "" }
        return ns.substring(with: range)
    }

    private func chapterBody(_ chapter: DriveChapter) -> String {
        let ns = text as NSString
        let start = min(max(chapter.contentStart, 0), ns.length)
        let end = min(max(chapter.end, start), ns.length)
        return ns.substring(with: NSRange(location: start, length: end - start))
    }

    private func chapterTitle(forOffset offset: Int) -> String {
        guard !chapters.isEmpty else { return "正文" }
        return chapters.last(where: { $0.start <= offset })?.title ?? "正文"
    }

    private func selectChapter(_ chapter: DriveChapter) {
        showTOC = false
        if mode == .paging {
            if let index = pages.firstIndex(where: { NSMaxRange($0) > chapter.start }) {
                pageIndex = index
            }
            currentOffset = chapter.start
        } else {
            jumpChapter = chapter.index
            currentOffset = chapter.start
        }
    }

    @MainActor
    private func load() async {
        loading = true
        errorText = nil
        do {
            let content = try await target.service.textContent(id: target.fileID)
            text = content.text
            truncated = content.truncated
            chapters = DriveChapterParser.parse(content.text)
            let total = (content.text as NSString).length
            let saved = UserDefaults.standard.integer(forKey: progressKey)
            currentOffset = min(max(saved, 0), max(0, total))
            restoredOffset = currentOffset
            loading = false
        } catch {
            errorText = "正文加载失败：\(DriveErrorText.describe(error))"
            loading = false
        }
    }
}

// MARK: - 目录

private struct DriveTOCSheet: View {
    let chapters: [DriveChapter]
    let currentOffset: Int
    let onSelect: (DriveChapter) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if chapters.isEmpty {
                    EmptyStateView(icon: "list.bullet.indent",
                                   title: "没有识别到章节",
                                   message: "正文里没有「第一章 / Chapter 1 / 序章」这类标题，可直接在阅读页上下滚动。")
                        .padding(DS.Spacing.lg)
                } else {
                    VStack(spacing: 0) {
                        ForEach(chapters) { chapter in
                            Button {
                                onSelect(chapter)
                            } label: {
                                HStack(spacing: DS.Spacing.control) {
                                    Text(String(format: "%02d", chapter.index + 1))
                                        .font(DS.Typography.label)
                                        .foregroundStyle(isCurrent(chapter)
                                                         ? DS.Palette.accent
                                                         : DS.Palette.text5)
                                        .frame(width: 26, alignment: .leading)
                                    Text(chapter.title)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(isCurrent(chapter)
                                                         ? DS.Palette.text1
                                                         : DS.Palette.text3)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, DS.Layout.gutter)
                                .padding(.vertical, DS.Spacing.md)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(DS.Palette.separator).frame(height: 1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .studyToneColorScheme()
    }

    private func isCurrent(_ chapter: DriveChapter) -> Bool {
        let offset = max(currentOffset, 0)
        return chapter.start <= offset && (chapter.end > offset || chapter.index == chapters.count - 1)
    }
}

// MARK: - 阅读设置

private struct DriveReaderSettingsSheet: View {
    @Binding var fontSize: Double
    @Binding var lineSpacing: Double
    @Binding var themeRaw: String
    @Binding var modeRaw: String

    @Environment(\.dismiss) private var dismiss

    private var theme: DriveReaderTheme {
        DriveReaderTheme(rawValue: themeRaw) ?? .paper
    }

    private var mode: DriveReaderMode {
        DriveReaderMode(rawValue: modeRaw) ?? .paging
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.airy) {
                    settingBlock(title: "字号", value: "\(Int(fontSize))") {
                        Slider(value: $fontSize, in: 14...32, step: 1)
                            .tint(textAccent)
                    }

                    settingBlock(title: "行距", value: String(format: "%.1f", lineSpacing)) {
                        Slider(value: $lineSpacing, in: 1.5...2.6, step: 0.1)
                            .tint(textAccent)
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("背景主题")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(theme.textColor)
                        HStack(spacing: DS.Spacing.sm) {
                            ForEach(DriveReaderTheme.allCases) { item in
                                Button {
                                    themeRaw = item.rawValue
                                } label: {
                                    VStack(spacing: DS.Spacing.xs) {
                                        RoundedRectangle(cornerRadius: DS.Layout.marker)
                                            .fill(item.background)
                                            .frame(height: 32)
                                            .overlay {
                                                RoundedRectangle(cornerRadius: DS.Layout.marker)
                                                    .stroke(theme.textColor.opacity(item == theme ? 0.9 : 0.18),
                                                            lineWidth: item == theme ? 2 : 1)
                                            }
                                        Text(item.title)
                                            .font(DS.Typography.micro)
                                            .foregroundStyle(theme.secondaryColor)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("翻页方式")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(theme.textColor)
                        HStack(spacing: DS.Spacing.sm) {
                            ForEach(DriveReaderMode.allCases) { item in
                                Button {
                                    modeRaw = item.rawValue
                                } label: {
                                    Text(item.title)
                                        .font(DS.Typography.small.weight(.medium))
                                        .foregroundStyle(item == mode ? theme.background : theme.textColor)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, DS.Spacing.control)
                                        .background(item == mode ? theme.textColor : theme.textColor.opacity(0.06))
                                        .overlay {
                                            Rectangle().stroke(theme.textColor.opacity(0.22), lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text("字号、行距、主题与翻页方式会记住，下次打开直接生效；阅读进度按文件单独保存。")
                        .font(DS.Typography.micro)
                        .foregroundStyle(theme.secondaryColor)
                        .lineSpacing(3)

                    Button {
                        dismiss()
                    } label: {
                        Text("完成")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(theme.background)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.md)
                            .background(theme.textColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(DS.Spacing.lg)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(theme.textColor)
                }
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .presentationDetents([.medium, .large])
    }

    private var textAccent: Color { theme.textColor }

    @ViewBuilder
    private func settingBlock<Content: View>(title: String,
                                             value: String,
                                             @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Text(title)
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(theme.textColor)
                Spacer()
                Text(value)
                    .font(DS.Typography.micro.monospaced())
                    .foregroundStyle(theme.secondaryColor)
            }
            content()
        }
    }
}
