import SwiftUI
import UIKit

struct PrintCenterPage: View {
    @State private var showSchool = false
    @EnvironmentObject private var store: LocalStore

    @State private var kind: StudyPrintKind = .mistakes
    @State private var subject = ""
    @State private var recentDays = 30
    @State private var includeAnswers = false
    @State private var includeAnalysis = true
    @State private var formulaSubjects: Set<String> = []
    @State private var reciteCategory = ""
    @State private var reciteAnswers = true
    @State private var preview: StudyPrintDocument?
    @State private var pdfURL: URL?
    @State private var shareFile: PrintShareFile?
    @State private var busy = false
    @State private var message: String?

    private var records: [ExamMistakeRecord] { ExamMistakeStore.records(from: store) }

    private var subjects: [String] {
        Array(Set(records.map(\.subjectText))).sorted()
    }

    private var reciteCategories: [String] {
        Array(Set(ReciteLibrary.passages.map(\.category))).sorted()
    }

    var body: some View {
        LSPage(no: "PR", en: "PRINT CENTER", title: "打印与导出",
               subtitle: "错题册、公式清单、背诵稿、周任务表，一次排成 A4。",
               sideTop: "PDF", sideBottom: "AIRPRINT") {

            kindCard
            optionsCard
            actionCard
            if let preview {
                previewCard(preview)
            }

            DSCard {
                Text("导出与打印共用同一份 A4 排版：先「生成 PDF」可预览页数，再选 AirPrint 或分享到「文件」App。所有内容都在本机生成，不上传。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
            }
        }
        .onAppear {
            subject = subjects.first ?? ""
        }
        .onChange(of: kind) { _, _ in
            preview = nil
            pdfURL = nil
            message = nil
        }
        .sheet(isPresented:$showSchool) { SchoolCheckInView() }
        .sheet(item: $shareFile) { file in
            PrintActivityView(url: file.url)
        }
        .alert("打印与导出", isPresented: Binding(get: { message != nil },
                                                set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - 选择类型

    private var kindCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "DOCUMENT / 资料类型", tag: kind.title)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(StudyPrintKind.allCases) { item in
                        Button {
                            kind = item
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(item.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(kind == item ? DS.Palette.text1 : DS.Palette.text3)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background {
                                CutCornerShape(cut: DS.Radius.cutSmall)
                                    .fill(kind == item ? DS.Palette.accentSoft : DS.Palette.card3)
                            }
                            .overlay {
                                CutCornerShape(cut: DS.Radius.cutSmall)
                                    .stroke(kind == item ? DS.Palette.accent.opacity(0.55) : DS.Palette.separator,
                                            lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(kind.subtitle)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - 选项

    @ViewBuilder
    private var optionsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "OPTIONS / 范围", tag: optionTag)
                switch kind {
                case .mistakes:
                    subjectPicker
                    chipRow(title: "时间", options: ["最近 7 天", "最近 30 天", "全部"],
                            selection: recentDays == 7 ? "最近 7 天" : (recentDays == 30 ? "最近 30 天" : "全部")) { value in
                        switch value {
                        case "最近 7 天": recentDays = 7
                        case "最近 30 天": recentDays = 30
                        default: recentDays = 0
                        }
                        preview = nil
                    }
                    toggleRow("显示参考答案", isOn: $includeAnswers)
                    toggleRow("显示解析", isOn: $includeAnalysis)
                case .formulas:
                    chipRow(title: "科目", options: ["全部"] + FormulaLibrary.subjects,
                            selection: formulaSubjects.isEmpty ? "全部" : formulaSubjects.sorted().joined(separator: " / ")) { value in
                        if value == "全部" {
                            formulaSubjects = []
                        } else {
                            if formulaSubjects.contains(value) {
                                formulaSubjects.remove(value)
                            } else {
                                formulaSubjects.insert(value)
                            }
                            if formulaSubjects.count == FormulaLibrary.subjects.count {
                                formulaSubjects = []
                            }
                        }
                        preview = nil
                    }
                    Text("可多选科目；再点一次取消。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                case .recitation:
                    chipRow(title: "分类", options: ["全部"] + reciteCategories,
                            selection: reciteCategory.isEmpty ? "全部" : reciteCategory) { value in
                        reciteCategory = value == "全部" ? "" : value
                        preview = nil
                    }
                    toggleRow("默写题附参考答案", isOn: $reciteAnswers)
                case .weekly:
                    Button { showSchool = true } label: {
                        Label("在校补录与编号清单 · A4 / A5",systemImage:"checklist").frame(minHeight:44)
                    }
                    Text("普通周表按周一至周日排序。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(2)
                }
            }
        }
    }

    private var optionTag: String {
        switch kind {
        case .mistakes:
            return subject.isEmpty ? "全部科目" : subject
        case .formulas:
            return formulaSubjects.isEmpty ? "全部科目" : "\(formulaSubjects.count) 科"
        case .recitation:
            return reciteCategory.isEmpty ? "全部篇目" : reciteCategory
        case .weekly:
            return StudyPrintBuilder.weekRange().start
        }
    }

    private var subjectPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("科目")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("全部", active: subject.isEmpty) {
                        subject = ""
                        preview = nil
                    }
                    ForEach(subjects, id: \.self) { item in
                        chip(item, active: subject == item) {
                            subject = item
                            preview = nil
                        }
                    }
                }
            }
        }
    }

    private func chipRow(title: String, options: [String], selection: String,
                         action: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                Text(selection)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineLimit(1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(options, id: \.self) { option in
                        let active = selection.contains(option)
                        chip(option, active: active) { action(option) }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text4)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background {
                    Rectangle().fill(active ? DS.Palette.accentSoft : DS.Palette.card3)
                }
                .overlay {
                    Rectangle().stroke(active ? DS.Palette.accent.opacity(0.5) : DS.Palette.separator,
                                       lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(get: { isOn.wrappedValue },
                             set: { value in
                                 isOn.wrappedValue = value
                                 preview = nil
                             })) {
            Text(title)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text2)
        }
        .tint(DS.Palette.accent)
    }

    // MARK: - 操作

    private var actionCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "OUTPUT / 输出", tag: busy ? "生成中" : "待生成")
                HStack(spacing: 8) {
                    Button {
                        generatePDF()
                    } label: {
                        HStack(spacing: 6) {
                            if busy { ProgressView().scaleEffect(0.7).tint(.white) }
                            Text("生成 PDF")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(busy)

                    Button {
                        printNow()
                    } label: {
                        Text("AirPrint").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .disabled(busy)
                }
                if let pdfURL {
                    HStack(spacing: 8) {
                        Button {
                            shareFile = PrintShareFile(url: pdfURL)
                        } label: {
                            Label("分享 / 存到文件", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        ShareLink(item: pdfURL) {
                            Text("系统分享")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    Text(pdfURL.lastPathComponent)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                if let message {
                    Text(message)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private func previewCard(_ doc: StudyPrintDocument) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 7) {
                LSCardHeader(kicker: "PREVIEW / 预览", tag: "约 \(doc.estimatedPages) 页")
                Text(doc.title)
                    .font(DS.Typography.heroTitle)
                    .foregroundStyle(DS.Palette.text1)
                Text(doc.subtitle)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                LSStatStrip(items: [
                    .init(value: "\(doc.itemCount)", label: "条目", hot: true),
                    .init(value: "\(doc.estimatedPages)", label: "预计页数"),
                    .init(value: "A4", label: "版式")
                ])
            }
        }
    }

    // MARK: - 生成

    private func build() -> StudyPrintDocument {
        switch kind {
        case .mistakes:
            return StudyPrintBuilder.mistakes(records: records,
                                              options: MistakePrintOptions(subject: subject,
                                                                           recentDays: recentDays == 0 ? nil : recentDays,
                                                                           includeAnswers: includeAnswers,
                                                                           includeAnalysis: includeAnalysis))
        case .formulas:
            return StudyPrintBuilder.formulas(subjects: formulaSubjects)
        case .recitation:
            return StudyPrintBuilder.recitation(category: reciteCategory, includeAnswers: reciteAnswers)
        case .weekly:
            return StudyPrintBuilder.weekly(tasks: store.allTasks(), status: { store.status(for: $0) })
        }
    }

    private func generatePDF() {
        busy = true
        message = nil
        let doc = build()
        preview = doc
        Task { @MainActor in
            defer { busy = false }
            guard let data = StudyPrintService.pdfData(from: doc) else {
                message = "PDF 生成失败，可能是内容为空或排版异常。"
                return
            }
            guard let url = StudyPrintService.writeTemporary(data, title: doc.title) else {
                message = "PDF 写入临时目录失败。"
                return
            }
            pdfURL = url
            message = "已生成 \(doc.itemCount) 条内容，约 \(doc.estimatedPages) 页。"
        }
    }

    private func printNow() {
        busy = true
        message = nil
        let doc = build()
        preview = doc
        Task { @MainActor in
            defer { busy = false }
            guard let data = StudyPrintService.pdfData(from: doc),
                  let url = StudyPrintService.writeTemporary(data, title: doc.title) else {
                message = "打印文件生成失败。"
                return
            }
            pdfURL = url
            StudyPrintService.print(url: url, jobName: doc.title)
        }
    }
}

private struct PrintShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

private struct PrintActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
