import Foundation
import SwiftUI
import UIKit
import Vision

// MARK: - #6 晚自习作业防烂尾真实耗时器（基于历史真实速度算预计几点写完 + 单科超时 10 分钟温和标星跳过）

struct HomeworkItemV3: Codable, Identifiable, Equatable {
    let id: String
    var subject: String
    var title: String
    var estimatedMinutes: Int
    var elapsedSeconds: Int
    var isDone: Bool
    var starredSkip: Bool
}

struct HomeworkDailyHistory: Codable, Equatable {
    let dateKey: String
    var plannedMinutes: Int
    var actualMinutes: Int
}

@MainActor
final class HomeworkPacerStore: ObservableObject {
    static let shared = HomeworkPacerStore()

    @Published var items: [HomeworkItemV3] = []
    @Published var activeItemID: String?
    @Published var isRunning: Bool = false
    @Published var overtimeAlertItemID: String?
    @Published private(set) var dailyHistory: [HomeworkDailyHistory] = []

    /// 各科历史真实单次作业平均耗时（分钟），越用越准
    @Published private(set) var subjectAvgMinutes: [String: Int] = [
        "数学": 35, "物理": 30, "化学": 25, "英语": 25, "语文": 20, "生物": 20, "地理": 20
    ]

    private let itemsKey = "todayos.homework.pacer.items.v1"
    private let avgKey = "todayos.homework.pacer.avg.v1"
    private let historyKey = "todayos.homework.pacer.history.v1"
    private var timer: Timer?

    private init() {
        load()
    }

    var pendingItems: [HomeworkItemV3] { items.filter { !$0.isDone } }
    var doneCount: Int { items.filter(\.isDone).count }

    var remainingMinutes: Int {
        pendingItems.reduce(0) { acc, item in
            let usedMin = item.elapsedSeconds / 60
            return acc + max(5, item.estimatedMinutes - usedMin)
        }
    }

    var predictedFinishTimeString: String {
        let target = Date().addingTimeInterval(TimeInterval(remainingMinutes * 60))
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: target)
    }

    var activeItem: HomeworkItemV3? {
        if let id = activeItemID, let found = items.first(where: { $0.id == id && !$0.isDone }) {
            return found
        }
        return pendingItems.first
    }

    func addHomework(subject: String, title: String, customMinutes: Int? = nil) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let est = customMinutes ?? subjectAvgMinutes[subject] ?? 25
        let item = HomeworkItemV3(
            id: UUID().uuidString.lowercased(),
            subject: subject,
            title: clean,
            estimatedMinutes: max(5, est),
            elapsedSeconds: 0,
            isDone: false,
            starredSkip: false
        )
        items.append(item)
        if activeItemID == nil { activeItemID = item.id }
        recordTodayHistory()
        persist()
    }

    func startOrToggleTimer(for itemID: String? = nil) {
        let targetID = itemID ?? activeItem?.id
        guard let targetID else { return }
        if isRunning && activeItemID == targetID {
            pauseTimer()
            return
        }
        activeItemID = targetID
        isRunning = true
        overtimeAlertItemID = nil
        GeminiPetStore.shared.setFocusSilence(true)

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, let id = self.activeItemID,
                      let idx = self.items.firstIndex(where: { $0.id == id }) else { return }
                self.items[idx].elapsedSeconds += 1
                let overLimitSec = (self.items[idx].estimatedMinutes + 10) * 60
                if self.items[idx].elapsedSeconds == overLimitSec {
                    self.overtimeAlertItemID = id
                    TodayOSHapticsEngine.shared.playExamSectionDoublePulse()
                }
                if self.items[idx].elapsedSeconds % 30 == 0 {
                    self.recordTodayHistory()
                    self.persist()
                }
            }
        }
    }

    func pauseTimer() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        GeminiPetStore.shared.setFocusSilence(false)
        recordTodayHistory()
        persist()
    }

    func completeItem(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isDone = true
        let actualMin = max(5, Int(round(Double(items[idx].elapsedSeconds) / 60.0)))
        if items[idx].elapsedSeconds >= 120 {
            let sub = items[idx].subject
            let old = subjectAvgMinutes[sub] ?? items[idx].estimatedMinutes
            subjectAvgMinutes[sub] = Int(round(Double(old) * 0.65 + Double(actualMin) * 0.35))
        }
        if activeItemID == id {
            pauseTimer()
            activeItemID = pendingItems.first?.id
        }
        overtimeAlertItemID = nil
        recordTodayHistory()
        persist()
        DSHaptics.success()
        GlobalToastCenter.shared.show("已完成「\(items[idx].title)」，已自动校准你的\(items[idx].subject)真实速度")
    }

    func starAndSkipToNext(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].starredSkip = true
        let skipped = items.remove(at: idx)
        items.append(skipped)
        overtimeAlertItemID = nil
        pauseTimer()
        if let next = pendingItems.first {
            activeItemID = next.id
            GlobalToastCenter.shared.show("已标星跳过，先保「\(next.subject) · \(next.title)」进度，收尾再回头磕")
        }
        persist()
    }

    func removeItem(_ id: String) {
        if activeItemID == id { pauseTimer() }
        items.removeAll { $0.id == id }
        persist()
    }

    func clearDone() {
        items.removeAll { $0.isDone }
        persist()
    }

    private func recordTodayHistory() {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        let key = f.string(from: Date())
        let planned = items.reduce(0) { $0 + $1.estimatedMinutes }
        let actual = items.reduce(0) { $0 + ($1.elapsedSeconds / 60) }
        if let idx = dailyHistory.firstIndex(where: { $0.dateKey == key }) {
            dailyHistory[idx].plannedMinutes = planned
            dailyHistory[idx].actualMinutes = actual
        } else {
            dailyHistory.append(HomeworkDailyHistory(dateKey: key, plannedMinutes: planned, actualMinutes: actual))
            if dailyHistory.count > 14 { dailyHistory.removeFirst(dailyHistory.count - 14) }
        }
    }

    private func load() {
        let d = UserDefaults.standard
        if let raw = d.data(forKey: itemsKey), let list = try? JSONDecoder().decode([HomeworkItemV3].self, from: raw) {
            items = list
            activeItemID = list.first(where: { !$0.isDone })?.id
        }
        if let rawA = d.data(forKey: avgKey), let dict = try? JSONDecoder().decode([String: Int].self, from: rawA) {
            subjectAvgMinutes = dict
        }
        if let rawH = d.data(forKey: historyKey), let hist = try? JSONDecoder().decode([HomeworkDailyHistory].self, from: rawH) {
            dailyHistory = hist
        }
    }

    private func persist() {
        let d = UserDefaults.standard
        if let raw = try? JSONEncoder().encode(items) { d.set(raw, forKey: itemsKey) }
        if let rawA = try? JSONEncoder().encode(subjectAvgMinutes) { d.set(rawA, forKey: avgKey) }
        if let rawH = try? JSONEncoder().encode(dailyHistory) { d.set(rawH, forKey: historyKey) }
    }
}

struct HomeworkPacerPage: View {
    @ObservedObject private var pacer = HomeworkPacerStore.shared
    @State private var subject: String = "数学"
    @State private var titleText: String = ""
    @State private var customMin: Int = 35
    @State private var showBlackboardScanner = false

    private let subjects = ["数学", "物理", "化学", "英语", "语文", "生物", "地理"]

    var body: some View {
        LSPage(no: "PACE", en: "HOMEWORK", title: "晚自习作业防烂尾",
               subtitle: "根据你的真实做题速度算今晚几点写完，单科超时 10 分钟提醒先标星跳过保全局。",
               sideTop: "预计 \(pacer.predictedFinishTimeString)", sideBottom: "剩 \(pacer.remainingMinutes)m", back: true) {

            // 1. 当前正在写的主计时卡
            if let cur = pacer.activeItem {
                let usedMin = cur.elapsedSeconds / 60
                let isOver = usedMin >= cur.estimatedMinutes + 10
                DSHeroCard(accent: isOver ? DS.Palette.warning : DS.Palette.accent) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text("\(cur.subject) · 预估 \(cur.estimatedMinutes) 分钟")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            Text("今晚预计 \(pacer.predictedFinishTimeString) 全部写完")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                        }

                        Text(cur.title)
                            .font(DS.Typography.heroTitle)
                            .foregroundStyle(DS.Palette.text1)

                        Text(String(format: "%02d:%02d", cur.elapsedSeconds / 60, cur.elapsedSeconds % 60))
                            .font(.system(size: 40, weight: .bold, design: .monospaced))
                            .foregroundStyle(isOver ? DS.Palette.warning : DS.Palette.text1)

                        if isOver || pacer.overtimeAlertItemID == cur.id {
                            Text("已超预估 10 分钟：建议先「标星跳过」保住后面科目作业，全部写完再回头磕！")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.warning)
                        }

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                DSHaptics.tap()
                                pacer.startOrToggleTimer(for: cur.id)
                            } label: {
                                Label(pacer.isRunning && pacer.activeItemID == cur.id ? "暂停计时" : "开始写这一项",
                                      systemImage: pacer.isRunning && pacer.activeItemID == cur.id ? "pause.fill" : "play.fill")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("标星跳过") {
                                DSHaptics.tap()
                                pacer.starAndSkipToNext(cur.id)
                            }
                            .frame(minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button("写完了") {
                                pacer.completeItem(cur.id)
                            }
                            .frame(minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            // 2. 15 秒快录今晚作业（支持拍黑板作业表拆行）
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack {
                        Text("15 秒录入今晚作业")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Spacer()
                        Button {
                            DSHaptics.tap()
                            showBlackboardScanner = true
                        } label: {
                            Label("拍黑板作业表", systemImage: "camera")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                        .buttonStyle(.plain)
                        .disabled(!DocumentScanner.isAvailable)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(subjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    subject = sub
                                    customMin = pacer.subjectAvgMinutes[sub] ?? 25
                                }
                                .font(.system(size: 12, weight: subject == sub ? .bold : .medium))
                                .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Spacing.tight)
                                .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("如：导数练习卷第1-6题", text: $titleText)
                            .font(DS.Typography.body)
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        Stepper("\(customMin)m", value: $customMin, in: 5...120, step: 5)
                            .font(DS.Typography.caption)
                            .frame(width: 126)
                    }

                    Button("加入今晚作业清单") {
                        DSHaptics.tap()
                        pacer.addHomework(subject: subject, title: titleText, customMinutes: customMin)
                        titleText = ""
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(LSButtonStyle(kind: .primary))
                    .disabled(titleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            // 3. 今晚全部作业清单
            if !pacer.items.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack {
                            Text("今晚清单（\(pacer.doneCount)/\(pacer.items.count)）")
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            if pacer.doneCount > 0 {
                                Button("清理已完成") { pacer.clearDone() }
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                        }

                        ForEach(pacer.items) { item in
                            HStack(spacing: DS.Spacing.control) {
                                Button {
                                    if !item.isDone { pacer.completeItem(item.id) }
                                } label: {
                                    Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                        .font(DS.Typography.reading)
                                        .foregroundStyle(item.isDone ? DS.Palette.success : DS.Palette.text3)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    HStack(spacing: DS.Spacing.xs) {
                                        Text(item.subject)
                                            .font(DS.Typography.tag)
                                            .foregroundStyle(DS.Palette.subject(item.subject))
                                        Text(item.title)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(item.isDone ? DS.Palette.text4 : DS.Palette.text1)
                                            .strikethrough(item.isDone)
                                        if item.starredSkip {
                                            Text("★待回头磕")
                                                .font(DS.Typography.tag)
                                                .foregroundStyle(DS.Palette.warning)
                                        }
                                    }
                                    Text("预估 \(item.estimatedMinutes)m · 已用 \(item.elapsedSeconds / 60)m")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text3)
                                }
                                Spacer()
                                if !item.isDone {
                                    Button("切换") {
                                        pacer.activeItemID = item.id
                                    }
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.brass)
                                }
                            }
                            .padding(.vertical, DS.Spacing.tight)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showBlackboardScanner) {
            DocumentScanner { imgs in
                if let first = imgs.first { parseHomeworkBlackboard(first) }
            }
        }
    }

    private func parseHomeworkBlackboard(_ img: UIImage) {
        guard let cg = img.cgImage else { return }
        Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans"]
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            let lines = (req.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 3 }
            await MainActor.run {
                let subs = ["数学", "物理", "化学", "英语", "语文", "生物", "地理"]
                var added = 0
                for line in lines.prefix(8) {
                    let sub = subs.first(where: { line.contains($0) }) ?? "数学"
                    pacer.addHomework(subject: sub, title: line)
                    added += 1
                }
                GlobalToastCenter.shared.show("已从黑板照片自动拆入 \(added) 项今晚作业")
            }
        }
    }
}
