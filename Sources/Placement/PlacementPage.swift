import SwiftUI
import PhotosUI
import UIKit

// MARK: - 成绩档案页

struct PlacementPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var placement: PlacementStore

    @State private var target: EditorTarget?
    @State private var syncing = false

    private struct EditorTarget: Identifiable {
        let subject: String
        let record: PlacementRecord?
        var id: String { subject }
    }

    var body: some View {
        LSPage(no: "16", en: "PLACEMENT", title: "成绩档案",
               subtitle: "填分数即可，卷子图片可选。数据本机一份、服务端一份。",
               sideTop: "\(placement.completedSubjects.count)/7",
               sideBottom: placement.canGenerateAdvice ? "READY" : "NEED 3") {
            summaryCard

            LSSection(index: "01", title: "分科填报", trailing: "填分数 / 可选卷子")

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    ForEach(KnowledgeSubject.allCases) { subject in
                        subjectRow(subject.rawValue)
                    }
                }
            }

            if !placement.hasAny {
                Text("不用做题测评。至少填 3 科、且包含语文/数学/英语之一，攻略才会有把握地下结论。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }

            HStack {
                LSSection(index: "02", title: "记录", trailing: "\(placement.visibleRecords.count)")
                Spacer()
                Button(syncing ? "同步中" : "同步") {
                    syncing = true
                    Task {
                        await placement.syncNow()
                        syncing = false
                    }
                }
                .font(DS.Typography.label)
                .buttonStyle(.plain)
                .foregroundStyle(DS.Palette.accent)
            }

            DSCard(padding: DS.Spacing.md) {
                if placement.visibleRecords.isEmpty {
                    Text("还没有成绩记录。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    VStack(spacing: 0) {
                        ForEach(placement.visibleRecords.sorted(by: { $0.sortKey > $1.sortKey })) { record in
                            recordRow(record)
                        }
                    }
                }
            }

            if let message = placement.lastMessage {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
        .onAppear {
            placement.prepare(store: store, sync: sync, auth: auth)
        }
        .sheet(item: $target) { item in
            PlacementEditorPage(subject: item.subject, record: item.record)
                .environmentObject(placement)
        }
    }

    private var summaryCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "SUMMARY / 档案状态",
                             tag: placement.canGenerateAdvice ? "可出攻略" : "\(placement.completedSubjects.count)/7")
                HStack(spacing: DS.Spacing.sm) {
                    LSKPI(label: "SUBJECTS / 已填", value: "\(placement.completedSubjects.count)", hot: placement.canGenerateAdvice)
                    LSKPI(label: "PENDING / 待传", value: "\(placement.pendingCount)")
                }
                Text(placement.canGenerateAdvice
                     ? "已满足生成条件。攻略会综合最新成绩、近 7 天错题、记忆强度与停学天数。"
                     : "还差 \(max(0, 3 - placement.completedSubjects.count)) 科，或缺少语文/数学/英语之一。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }
        }
    }

    private func subjectRow(_ subject: String) -> some View {
        let record = placement.latest(for: subject)
        return Button {
            target = EditorTarget(subject: subject, record: record)
        } label: {
            HStack(spacing: DS.Spacing.sm) {
                Rectangle()
                    .fill(DS.Palette.subject(subject))
                    .frame(width: 3, height: 26)
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(subject)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Text(record == nil ? "未填报" : (record?.examName.isEmpty == false ? record!.examName : "已填报"))
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let record {
                    Text("\(Self.number(record.score)) / \(Self.number(record.fullScore))")
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.text2)
                    if record.image != nil {
                        Image(systemName: "photo")
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.brass)
                    }
                } else {
                    Text("填写")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.accent)
                }
                Image(systemName: "chevron.right")
                    .font(DS.Typography.micro)
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(.vertical, DS.Spacing.control)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func recordRow(_ record: PlacementRecord) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("\(record.subject) · \(Self.number(record.score)) / \(Self.number(record.fullScore))")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                Text([record.examDate, record.examName, record.source == "paper" ? "卷子" : "手填"]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(syncLabel(record.syncState))
                .font(DS.Typography.label)
                .foregroundStyle(record.syncState == "synced" ? DS.Palette.success : DS.Palette.text4)
            Button {
                target = EditorTarget(subject: record.subject, record: record)
            } label: {
                Image(systemName: "pencil")
                    .font(DS.Typography.micro)
                    .foregroundStyle(DS.Palette.text4)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func syncLabel(_ state: String) -> String {
        switch state {
        case "synced": return "已同步"
        case "failed": return "待补传"
        case "deleted": return "删除中"
        default: return "本机"
        }
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}

// MARK: - 单科编辑

struct PlacementEditorPage: View {
    let subject: String
    let record: PlacementRecord?

    @EnvironmentObject private var placement: PlacementStore
    @Environment(\.dismiss) private var dismiss

    @State private var score = ""
    @State private var fullScore = ""
    @State private var examName = ""
    @State private var examDate = ""
    @State private var pickedData: Data?
    @State private var pickedImage: UIImage?
    @State private var removeImage = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var error: String?

    private var displayImage: UIImage? {
        pickedImage ?? record.flatMap { placement.image(for: $0.id) }
    }

    private var displayBytes: Int {
        pickedData?.count ?? record?.image?.bytes ?? 0
    }

    var body: some View {
        LSPage(no: "16.1", en: "SCORE", title: subject,
               subtitle: "分数必填；卷子图片可选，存原图不压缩。",
               sideTop: record == nil ? "NEW" : "EDIT",
               sideBottom: "LOCAL + CLOUD") {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "SCORE / 分数")
                    HStack(spacing: DS.Spacing.sm) {
                        field("分数", text: $score, placeholder: "如 112")
                        Text("/")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.text4)
                        field("满分", text: $fullScore, placeholder: "150")
                    }
                    Text("满分范围 1–750；允许小数（如 112.5）。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "EXAM / 考试信息", tag: "可选")
                    field("考试名称", text: $examName, placeholder: "如 高二上期中")
                    field("考试日期", text: $examDate, placeholder: "2026-11-20")
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "PAPER / 卷子图片",
                                 tag: displayImage == nil ? "未选" : "已选")
                    if let ui = displayImage {
                        Image(uiImage: ui)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        Text("原图保存，不压缩 · \(Self.sizeText(displayBytes))")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Text(displayImage == nil ? "选择卷子图片" : "更换图片")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    if displayImage != nil {
                        Button("移除图片") {
                            pickedData = nil
                            pickedImage = nil
                            removeImage = true
                        }
                        .buttonStyle(LSButtonStyle(kind: .danger))
                    }

                    Text("原图原样保存；每科只保留最新 1 张，旧图会从档案里移除。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
            }

            if let error {
                ErrorBanner(message: error)
            }

            Button("保存") { save() }
                .buttonStyle(LSButtonStyle(kind: .primary))

            if let record {
                Button("删除这条记录") {
                    placement.deleteRecord(id: record.id)
                    dismiss()
                }
                .buttonStyle(LSButtonStyle(kind: .danger))
            }
        }
        .onAppear(perform: load)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let ui = UIImage(data: data) else {
                    error = "读不到这张图片，换一张试试。"
                    return
                }
                pickedData = data
                pickedImage = ui
                removeImage = false
                error = nil
            }
        }
    }

    private static func sizeText(_ bytes: Int) -> String {
        guard bytes > 0 else { return "0 B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        return String(format: "%.1f MB", kb / 1024)
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            TextField(placeholder, text: text)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text1)
                .keyboardType(label == "考试名称" || label == "考试日期" ? .default : .decimalPad)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.sm)
                .studyPanel(DS.Palette.card3)
        }
    }

    private func load() {
        guard let record else {
            fullScore = PlacementPage.number(PlacementDefaults.fullScore(for: subject))
            return
        }
        score = PlacementPage.number(record.score)
        fullScore = PlacementPage.number(record.fullScore)
        examName = record.examName
        examDate = record.examDate
    }

    private func save() {
        error = nil
        guard let scoreValue = Double(score.trimmingCharacters(in: .whitespaces)),
              let fullValue = Double(fullScore.trimmingCharacters(in: .whitespaces)) else {
            error = "分数和满分都要填数字。"
            return
        }
        let hasImageAfterSave = pickedData != nil || (!removeImage && record?.image != nil)
        guard let saved = placement.addRecord(subject: subject,
                                              score: scoreValue,
                                              fullScore: fullValue,
                                              examName: examName,
                                              examDate: examDate,
                                              source: hasImageAfterSave ? "paper" : "manual",
                                              imageData: pickedData,
                                              removeImage: removeImage,
                                              editingID: record?.id) else {
            error = placement.lastMessage ?? "保存失败，检查分数范围。"
            return
        }
        _ = saved
        dismiss()
    }
}

// MARK: - 首次登录引导 / 补录

struct PlacementOnboardingView: View {
    @EnvironmentObject private var placement: PlacementStore
    @Environment(\.dismiss) private var dismiss

    @State private var scores: [String: String] = [:]
    @State private var fullScores: [String: String] = [:]
    @State private var error: String?

    var body: some View {
        LSPage(no: "16.2", en: "ONBOARD", title: "先填一次成绩",
               subtitle: "不用做题。填最近一次考试分数，攻略才有依据。",
               sideTop: "7 SUBJECTS", sideBottom: "2 MIN") {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "HOW / 怎么用", tag: "可跳过")
                    Text("只填分数就行；卷子图片可以之后在成绩档案里补。至少 3 科、且包含语文/数学/英语之一，才会生成综合攻略。")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(3)
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    ForEach(KnowledgeSubject.allCases) { subject in
                        HStack(spacing: DS.Spacing.sm) {
                            Text(subject.rawValue)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.subject(subject.rawValue))
                                .frame(width: 40, alignment: .leading)
                            TextField("分数", text: scoreBinding(subject.rawValue))
                                .font(DS.Typography.body)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 64)
                                .padding(.vertical, DS.Spacing.tight)
                                .padding(.horizontal, DS.Spacing.tight)
                                .background(DS.Palette.card3)
                            Text("/")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text5)
                            TextField("满分", text: fullBinding(subject.rawValue))
                                .font(DS.Typography.body)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 56)
                                .padding(.vertical, DS.Spacing.tight)
                                .padding(.horizontal, DS.Spacing.tight)
                                .background(DS.Palette.card3)
                            Spacer(minLength: 2)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }

            if let error {
                ErrorBanner(message: error)
            }

            Button("保存并生成攻略") { save() }
                .buttonStyle(LSButtonStyle(kind: .primary))

            Button("稍后再说（7 天内不再提示）") {
                placement.snooze()
                dismiss()
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
        .onAppear(perform: loadDefaults)
    }

    private func scoreBinding(_ subject: String) -> Binding<String> {
        Binding(
            get: { scores[subject] ?? "" },
            set: { scores[subject] = $0 }
        )
    }

    private func fullBinding(_ subject: String) -> Binding<String> {
        Binding(
            get: { fullScores[subject] ?? "" },
            set: { fullScores[subject] = $0 }
        )
    }

    private func loadDefaults() {
        for subject in KnowledgeSubject.allCases where fullScores[subject.rawValue] == nil {
            fullScores[subject.rawValue] = PlacementPage.number(PlacementDefaults.fullScore(for: subject.rawValue))
        }
    }

    private func save() {
        error = nil
        var savedCount = 0
        for subject in KnowledgeSubject.allCases {
            let raw = (scores[subject.rawValue] ?? "").trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty, let value = Double(raw) else { continue }
            let fullRaw = (fullScores[subject.rawValue] ?? "").trimmingCharacters(in: .whitespaces)
            let full = Double(fullRaw) ?? PlacementDefaults.fullScore(for: subject.rawValue)
            guard value >= 0, value <= full, full >= 1, full <= 750 else {
                error = "\(subject.rawValue) 的分数需要在 0–满分之间。"
                return
            }
            placement.addRecord(subject: subject.rawValue,
                                score: value,
                                fullScore: full,
                                examName: "",
                                examDate: "",
                                source: "manual",
                                imageData: nil)
            savedCount += 1
        }
        guard savedCount > 0 else {
            error = "至少填 1 科；也可以先点「稍后再说」。"
            return
        }
        placement.markOnboarded()
        dismiss()
    }
}
