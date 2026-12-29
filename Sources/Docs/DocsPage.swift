import SwiftUI
import Combine
import PDFKit
import QuickLook
import UIKit

// MARK: - 状态

@MainActor
final class DocsStore: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    weak var sync: SyncEngine?
    private(set) var service: DocsService?

    @Published private(set) var docs: [DocsItem] = []
    @Published private(set) var state: LoadState = .idle
    @Published var filter: String = "全部"

    @Published private(set) var generating = false
    @Published private(set) var genText = ""
    @Published private(set) var genPercent = 0
    @Published private(set) var genError: String?
    @Published private(set) var lastCompletedId: String?

    var visibleDocs: [DocsItem] {
        guard filter != "全部" else { return docs }
        if filter == "其他" {
            return docs.filter { $0.subject != "物理" }
        }
        return docs.filter { $0.subject == filter }
    }

    var subjects: [String] {
        var list: [String] = ["全部"]
        for doc in docs where !doc.subject.isEmpty && !list.contains(doc.subject) {
            list.append(doc.subject)
        }
        if list.count > 2 && !list.contains("其他") { list.append("其他") }
        return list
    }

    func attach(_ engine: SyncEngine) {
        sync = engine
    }

    func loadIfNeeded() async {
        if case .idle = state { await load() }
    }

    func load(silent: Bool = false) async {
        guard let sync else {
            state = .failed("同步引擎未就绪，请重新进入学习文档。")
            return
        }
        guard let endpoint = await sync.examEndpoint() else {
            state = .failed("没有可用的服务端地址，请到「我的 → 设置」检查服务端地址与登录状态。")
            return
        }

        let client = DocsService(baseURL: endpoint.baseURL,
                                 user: endpoint.user,
                                 token: endpoint.token)
        service = client

        if !silent { state = .loading }
        do {
            docs = try await client.list()
            state = .ready
        } catch {
            let message = DriveErrorText.describe(error)
            state = .failed(message)
        }
    }

    func generate(title: String, prompt: String, subject: String, format: String) async {
        guard let service else {
            genError = "文档服务还没准备好，请先刷新列表。"
            return
        }
        generating = true
        genError = nil
        genPercent = 3
        genText = "正在提交任务…"
        lastCompletedId = nil

        do {
            let jobId = try await service.create(title: title,
                                                prompt: prompt,
                                                subject: subject,
                                                format: format)
            genText = "任务已排队，正在请求 AI 撰写…"

            var attempts = 0
            while attempts < 170 {
                try await Task.sleep(nanoseconds: 1_200_000_000)
                let job = try await service.job(id: jobId)
                genPercent = max(3, min(100, job.percent))
                if !job.progress.isEmpty { genText = job.progress }

                switch job.status {
                case "done":
                    genPercent = 100
                    genText = "已完成，文档已归档到列表"
                    lastCompletedId = job.docId
                    await load(silent: true)
                    generating = false
                    if let id = lastCompletedId {
                        filter = "全部"
                        NotificationCenter.default.post(name: .docsCompleted, object: id)
                    }
                    return
                case "failed":
                    throw APIError.server(job.error.isEmpty ? "生成失败" : job.error)
                default:
                    break
                }
                attempts += 1
            }
            throw APIError.server("生成超时，请稍后在列表里刷新，或到网页端查看任务状态。")
        } catch {
            genError = DriveErrorText.describe(error)
            genText = "生成失败"
            generating = false
        }
    }
}

extension Notification.Name {
    static let docsCompleted = Notification.Name("DocsCompleted")
}

// MARK: - 页面

struct DocsPreviewTarget: Identifiable {
    let item: DocsItem
    let format: String
    var id: String { item.id + ":" + format }
}

struct DocsPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = DocsStore()

    @State private var showCompose = false
    @State private var previewTarget: DocsPreviewTarget?

    var body: some View {
        LSPage(no: "18", en: "DOCS", title: "学习文档",
               subtitle: "AI 生成的讲义 · PDF / Word 双格式",
               sideTop: "CLOUD", sideBottom: "PDF / DOCX") {

            statusCard

            LSSection(index: "01", title: "文档库", trailing: "\(store.docs.count)")

            if !store.subjects.isEmpty && store.docs.count > 1 {
                filterRow
            }

            switch store.state {
            case .idle, .loading:
                loadingCard("正在读取服务端文档列表…")
            case .failed(let message):
                errorCard(message)
            case .ready:
                if store.visibleDocs.isEmpty {
                    emptyCard
                } else {
                    ForEach(store.visibleDocs) { item in
                        docRow(item)
                    }
                }
            }

            LSSection(index: "02", title: "生成", trailing: "AI")
            generateCard

            if store.generating || store.genError != nil {
                progressCard
            }
        }
        .task {
            await setup()
        }
        .onReceive(NotificationCenter.default.publisher(for: .docsCompleted)) { note in
            guard let id = note.object as? String,
                  let item = store.docs.first(where: { $0.id == id }) else { return }
            previewTarget = DocsPreviewTarget(item: item, format: item.preferredFormat)
        }
        .sheet(isPresented: $showCompose) {
            DocsComposeSheet(store: store)
        }
        .fullScreenCover(item: $previewTarget) { target in
            if let service = store.service {
                DocsPreviewView(target: target, service: service)
            } else {
                DocsPreviewView(target: target,
                                service: DocsService(baseURL: URL(string: "http://127.0.0.1:8000")!,
                                                     user: "",
                                                     token: nil))
            }
        }
    }

    @MainActor
    private func setup() async {
        store.attach(sync)
        await store.loadIfNeeded()
    }

    // MARK: - 顶部状态

    private var statusCard: some View {
        DSCard {
            HStack(spacing: DS.Spacing.control) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    LSCardHeader(kicker: "DOCS / 学习文档", tag: "SERVER")
                    Text("与网页端共用同一份文档列表。管理员把 PDF / DOCX 放进服务端 data\\docs 后，这里刷新即可看到。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
                Spacer(minLength: 6)
                Button {
                    Task { await store.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(DS.Typography.caption.weight(.semibold))
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            }
        }
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(store.subjects, id: \.self) { subject in
                    Button {
                        store.filter = subject
                    } label: {
                        Text(subject)
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(store.filter == subject ? DS.Palette.text1 : DS.Palette.text4)
                            .padding(.horizontal, DS.Spacing.control)
                            .padding(.vertical, DS.Spacing.tight)
                            .background {
                                CutCornerShape(cut: 6)
                                    .fill(store.filter == subject ? DS.Palette.accentSoft : Color.clear)
                            }
                            .overlay {
                                CutCornerShape(cut: 6)
                                    .stroke(store.filter == subject ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                            lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 列表

    private func docRow(_ item: DocsItem) -> some View {
        Button {
            previewTarget = DocsPreviewTarget(item: item, format: item.preferredFormat)
        } label: {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(item.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if !item.summary.isEmpty {
                            Text(item.summary)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(item.hasPDF ? "PDF" : "DOCX")
                        .font(DS.Typography.tag)
                        .tracking(0.8)
                        .foregroundStyle(item.hasPDF ? DS.Palette.accentBright : DS.Palette.cold)
                        .padding(.horizontal, DS.Spacing.tight)
                        .padding(.vertical, DS.Spacing.xxs)
                        .overlay {
                            Rectangle().stroke(DS.Palette.separator, lineWidth: 1)
                        }
                }

                HStack(spacing: DS.Spacing.tight) {
                    ForEach(item.formats, id: \.self) { format in
                        Text(format.uppercased())
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.text4)
                            .padding(.horizontal, DS.Spacing.xs)
                            .padding(.vertical, DS.Spacing.xxs)
                            .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }
                    }
                    Text([item.subject, item.dateText, item.sizeText].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .lineLimit(1)
                }
            }
            .padding(DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { CutCornerShape(cut: DS.Radius.cutSmall).fill(DS.Palette.card) }
            .overlay {
                CutCornerShape(cut: DS.Radius.cutSmall).stroke(DS.Palette.separator, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 生成

    private var generateCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text("直接向 AI 提需求，服务端生成 PDF + DOCX 并自动归档。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Button {
                    showCompose = true
                } label: {
                    HStack(spacing: DS.Spacing.tight) {
                        Image(systemName: "wand.and.stars")
                            .font(DS.Typography.small)
                        Text("新建学习文档")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
                .disabled(store.generating)
            }
        }
    }

    private var progressCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text(store.genError == nil ? "GENERATING / 生成中" : "FAILED / 生成失败")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(store.genError == nil ? DS.Palette.text4 : DS.Palette.danger)
                    Spacer()
                    Text("\(store.genPercent)%")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.Palette.separator)
                        Rectangle()
                            .fill(store.genError == nil ? DS.Palette.accent : DS.Palette.danger)
                            .frame(width: geo.size.width * CGFloat(max(0, min(100, store.genPercent))) / 100)
                    }
                }
                .frame(height: 3)
                Text(store.genError ?? store.genText)
                    .font(DS.Typography.small)
                    .foregroundStyle(store.genError == nil ? DS.Palette.text3 : DS.Palette.danger)
                    .lineSpacing(3)
            }
        }
    }

    // MARK: - 状态卡

    private func loadingCard(_ text: String) -> some View {
        DSCard {
            HStack(spacing: DS.Spacing.control) {
                ProgressView().tint(DS.Palette.accent)
                Text(text)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Button {
                    Task { await store.load() }
                } label: {
                    Text("重新加载").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private var emptyCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text("服务端还没有文档")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text2)
                Text("可以先用下面的「新建学习文档」生成一份；管理员也可以把现成的 PDF / DOCX 放进 data\\docs 目录，刷新即出现。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }
}

// MARK: - 生成表单

private struct DocsComposeSheet: View {
    @ObservedObject var store: DocsStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var prompt = ""
    @State private var subject = "物理"
    @State private var format = "both"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.control) {
                            fieldLabel("标题（可留空）")
                            TextField("例如：动量定理 · 复习讲义", text: $title)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.card3)
                                .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }

                            fieldLabel("学科")
                            TextField("物理", text: $subject)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.card3)
                                .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }

                            fieldLabel("格式")
                            Picker("格式", selection: $format) {
                                Text("PDF + DOCX").tag("both")
                                Text("只要 PDF").tag("pdf")
                                Text("只要 DOCX").tag("docx")
                            }
                            .pickerStyle(.segmented)
                        }
                    }

                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            fieldLabel("具体需求")
                            TextEditor(text: $prompt)
                                .frame(minHeight: 190)
                                .padding(DS.Spacing.sm)
                                .scrollContentBackground(.hidden)
                                .background(DS.Palette.card3)
                                .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }
                            Text("建议写清：章节、用途、篇幅，以及必须包含的板块（考点分层 / 公式与适用条件 / 例题 / 易错点 / 自测题）。")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text5)
                                .lineSpacing(3)
                        }
                    }
                }
                .padding(DS.Spacing.page)
            }
            .background(LSBackground())
            .navigationTitle("新建学习文档")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成") { submit() }
                        .foregroundStyle(DS.Palette.accentBright)
                        .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).count < 4)
                }
            }
        }
        .studyToneColorScheme()
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.label)
            .tracking(1.2)
            .foregroundStyle(DS.Palette.text4)
    }

    private func submit() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = format
        guard p.count >= 4 else { return }
        dismiss()
        Task { await store.generate(title: t, prompt: p, subject: s, format: f) }
    }
}

// MARK: - 预览

struct DocsPreviewView: View {
    let target: DocsPreviewTarget
    let service: DocsService

    @Environment(\.dismiss) private var dismiss

    @State private var pdfDocument: PDFDocument?
    @State private var localURL: URL?
    @State private var loading = true
    @State private var errorText: String?
    @State private var shareFile: DriveShareFile?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                if let errorText {
                    errorBanner(errorText)
                }
                content
            }
        }
        .task { await prepare() }
        .sheet(item: $shareFile) { item in
            DriveActivityView(url: item.url)
        }
        .studyToneColorScheme()
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(DS.Typography.body.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("返回")

            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(target.item.title)
                    .font(DS.Typography.caption.weight(.semibold))
                    .lineLimit(1)
                Text("\(target.format.uppercased()) · \(target.item.sizeText) · \(target.item.dateText)")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
            }

            Spacer(minLength: 6)

            Button {
                Task { await share() }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("分享")
            .disabled(localURL == nil)
        }
        .foregroundStyle(DS.Palette.text1)
        .padding(.horizontal, DS.Layout.gutter)
        .padding(.vertical, DS.Spacing.sm)
        .background(Color(hex: 0x0A0B0E))
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            VStack(spacing: DS.Spacing.md) {
                ProgressView().tint(DS.Palette.accent)
                Text("正在下载文档…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText {
            VStack(spacing: DS.Spacing.md) {
                Text(errorText)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                Button {
                    Task { await prepare() }
                } label: {
                    Text("重新加载").frame(width: 160)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
            .padding(DS.Layout.section)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if target.format == "pdf", let pdfDocument {
            DocsPDFView(document: pdfDocument)
        } else if let localURL {
            DocsQuickLookView(url: localURL)
                .background(Color.white)
        } else {
            VStack(spacing: DS.Spacing.control) {
                Image(systemName: "doc")
                    .font(DS.Typography.feature.weight(.light))
                    .foregroundStyle(DS.Palette.text4)
                Text("这份文档暂时没有可预览的格式")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(DS.Typography.micro)
                .foregroundStyle(DS.Palette.danger)
            Text(message)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.danger.opacity(0.10))
    }

    @MainActor
    private func prepare() async {
        loading = true
        errorText = nil
        do {
            let name = target.item.title + "." + target.format
            let url = try await service.download(id: target.item.id,
                                                 format: target.format,
                                                 name: name)
            localURL = url
            if target.format == "pdf" {
                let data = try Data(contentsOf: url)
                guard let document = PDFDocument(data: data) else {
                    throw APIError.badPayload
                }
                pdfDocument = document
            }
        } catch {
            errorText = "文档加载失败：\(DriveErrorText.describe(error))"
        }
        loading = false
    }

    @MainActor
    private func share() async {
        guard let localURL else { return }
        shareFile = DriveShareFile(url: localURL)
    }
}

// MARK: - 预览容器

private struct DocsPDFView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .black
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document {
            view.document = document
        }
    }
}

/// QuickLook 原生支持 DOCX / DOC / HTML，iOS 端因此不依赖第三方渲染。
private struct DocsQuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        controller.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController,
                               previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}