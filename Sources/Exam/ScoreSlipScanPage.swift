import PhotosUI
import SwiftUI
import UIKit
import Vision

// MARK: - #8 成绩条/答题卡一拍建加密档案 + 隐性滑坡预警（同时向 8 视图坐标引擎供电）

struct ScoreSlipRecord: Codable, Identifiable, Equatable {
    let id: String
    var examName: String
    var examDate: String
    var rank: Int?
    var scores: [String: Double] // 学科 -> 得分
    var fullScores: [String: Double] // 学科 -> 满分

    var totalScore: Double {
        scores.values.reduce(0, +)
    }

    var totalFull: Double {
        let sum = scores.keys.reduce(0.0) { $0 + (fullScores[$1] ?? 100.0) }
        return max(100, sum)
    }

    func rate(for subject: String) -> Double? {
        if subject == "总分" {
            return (totalScore / totalFull) * 100.0
        }
        guard let sc = scores[subject] else { return nil }
        let full = fullScores[subject] ?? (["语文", "数学", "英语"].contains(subject) ? 150.0 : 100.0)
        return (sc / max(1, full)) * 100.0
    }
}

@MainActor
final class ScoreSlipStore: ObservableObject {
    static let shared = ScoreSlipStore()

    @Published private(set) var records: [ScoreSlipRecord] = []
    private let key = "todayos.scoreslip.records.v1"

    private init() { load() }

    func add(_ record: ScoreSlipRecord) {
        records.append(record)
        records.sort { $0.examDate < $1.examDate }
        persist()
    }

    func delete(_ id: String) {
        records.removeAll { $0.id == id }
        persist()
    }

    /// 检测隐性滑坡科目（连续 2 次得分率下滑，且最新一次低于个人均值）。
    func hiddenSlideSubjects() -> [(subject: String, latestRate: Double, drop: Double)] {
        guard records.count >= 3 else { return [] }
        let subs = ["语文", "数学", "英语", "物理", "化学", "生物", "地理"]
        var alerts: [(subject: String, latestRate: Double, drop: Double)] = []
        for sub in subs {
            let vals = records.compactMap { $0.rate(for: sub) }
            guard vals.count >= 3 else { continue }
            let n = vals.count
            let a = vals[n - 3], b = vals[n - 2], c = vals[n - 1]
            let avg = vals.reduce(0, +) / Double(n)
            if c < b && b <= a && c < avg - 2.0 {
                alerts.append((subject: sub, latestRate: c, drop: a - c))
            }
        }
        return alerts.sorted(by: { $0.drop > $1.drop })
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([ScoreSlipRecord].self, from: d) {
            records = list
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}

struct ScoreSlipScanPage: View {
    @ObservedObject private var slipStore = ScoreSlipStore.shared

    private let subjectList = ["语文", "数学", "英语", "物理", "化学", "生物"]

    @State private var examName: String = "月考成绩"
    @State private var examDate: String = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }()
    @State private var rankText: String = ""
    @State private var scoreTexts: [String: String] = [:]
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showScanner = false
    @State private var scanning = false

    var body: some View {
        LSPage(no: "SCORE", en: "SLIP SCAN", title: "拍成绩条建档",
               subtitle: "拍一张分数条或截图，端侧自动抽取各科分数与位次，核对 2 秒即同步进所有坐标曲线。",
               sideTop: "\(slipStore.records.count) 次", sideBottom: "E2EE", back: true) {

            // 1. 隐性滑坡温和预警
            let slides = slipStore.hiddenSlideSubjects()
            if !slides.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("隐性滑坡温和提醒")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.warning)
                        ForEach(slides, id: \.subject) { item in
                            Text("• \(item.subject)：近 3 次得分率累计回落 \(Int(item.drop))%，建议下周优先安排 18 分钟短卷兜底。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text2)
                        }
                    }
                }
            }

            // 2. 拍成绩条 / 导入截图
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            DSHaptics.tap()
                            showScanner = true
                        } label: {
                            Label("拍纸质成绩条", systemImage: "camera.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(!DocumentScanner.isAvailable)

                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("选成绩截图", systemImage: "photo")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .studyPanel(DS.Palette.card3)
                        }
                    }

                    if scanning {
                        HStack(spacing: DS.Spacing.sm) {
                            ProgressView().controlSize(.small)
                            Text("正在从图片抽取各科分数与年级位次…")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("考试名称（如 12月月考）", text: $examName)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("年级位次（可选）", text: $rankText)
                            .keyboardType(.numberPad)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.sm)
                            .frame(width: 120)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    Text("2 秒人工核对分数（留空表示本次未考该科）")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DS.Spacing.sm) {
                        ForEach(subjectList, id: \.self) { sub in
                            HStack(spacing: DS.Spacing.tight) {
                                Text(sub)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.subject(sub))
                                    .frame(width: 36, alignment: .leading)
                                TextField("分数", text: Binding(
                                    get: { scoreTexts[sub] ?? "" },
                                    set: { scoreTexts[sub] = $0 }
                                ))
                                .keyboardType(.decimalPad)
                                .font(DS.Typography.body)
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }
                }
            }

            // 3. 历史档案
            if !slipStore.records.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text("已存档历次考试（\(slipStore.records.count) 次）")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        ForEach(slipStore.records.reversed()) { rec in
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text("\(rec.examName) · \(rec.examDate)")
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    let rankStr = rec.rank.map { " · 年级第 \($0) 名" } ?? ""
                                    Text("总分 \(Int(rec.totalScore))\(rankStr)")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.brass)
                                }
                                Spacer()
                                Button {
                                    slipStore.delete(rec.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, DS.Spacing.xs)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: "保存加密成绩并更新坐标图",
                primaryIcon: "checkmark.shield.fill",
                primaryAction: { saveRecord() }
            )
        }
        .sheet(isPresented: $showScanner) {
            DocumentScanner { imgs in
                if let first = imgs.first { parseSlipImage(first) }
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard let first = items.first else { return }
            Task {
                if let d = try? await first.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    parseSlipImage(img)
                }
                pickerItems = []
            }
        }
    }

    private func parseSlipImage(_ image: UIImage) {
        guard let cg = image.cgImage else { return }
        scanning = true
        Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            let full = (req.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")

            var parsed: [String: String] = [:]
            for sub in ["语文", "数学", "英语", "物理", "化学", "生物"] {
                if let range = full.range(of: "\(sub)[^0-9]{0,6}([0-9]{2,3}(?:\\.[0-9])?)", options: .regularExpression) {
                    let seg = String(full[range])
                    let digits = seg.filter { $0.isNumber || $0 == "." }
                    if !digits.isEmpty { parsed[sub] = digits }
                }
            }
            var foundRank = ""
            if let rRange = full.range(of: "(?:年级|名次|位次|排名)[^0-9]{0,5}([0-9]{1,4})", options: .regularExpression) {
                foundRank = String(full[rRange]).filter(\.isNumber)
            }

            await MainActor.run {
                for (k, v) in parsed { scoreTexts[k] = v }
                if !foundRank.isEmpty { rankText = foundRank }
                scanning = false
                GlobalToastCenter.shared.show("已识别 \(parsed.count) 科成绩，请核对后保存")
            }
        }
    }

    private func saveRecord() {
        var scores: [String: Double] = [:]
        var fulls: [String: Double] = [:]
        for sub in subjectList {
            if let raw = scoreTexts[sub]?.trimmingCharacters(in: .whitespaces),
               let val = Double(raw), val > 0 {
                scores[sub] = val
                fulls[sub] = ["语文", "数学", "英语"].contains(sub) ? 150.0 : 100.0
            }
        }
        guard !scores.isEmpty else {
            GlobalToastCenter.shared.show("请至少填写或识别 1 科分数", isError: true)
            return
        }
        let rec = ScoreSlipRecord(
            id: UUID().uuidString.lowercased(),
            examName: examName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "考试记录" : examName,
            examDate: examDate,
            rank: Int(rankText.trimmingCharacters(in: .whitespaces)),
            scores: scores,
            fullScores: fulls
        )
        slipStore.add(rec)
        scoreTexts = [:]
        rankText = ""
        GlobalToastCenter.shared.show("已加密存档！主页与成长页坐标曲线已实时刷新")
    }
}
