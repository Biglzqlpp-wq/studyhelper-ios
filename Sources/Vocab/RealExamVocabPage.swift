import PhotosUI
import SwiftUI
import UIKit

// MARK: - #4 英语阅读「真题踩坑生词 & 熟词生义」直入 SM-2 遗忘曲线（内置高频熟词生义速查库）

struct RealExamWordEntry: Codable, Identifiable, Equatable {
    let id: String
    var word: String
    var examMeaning: String
    var contextSentence: String
    var reviewLevel: Int
    var nextReviewAt: Date
}

struct RealExamVocabPage: View {
    @EnvironmentObject private var store: LocalStore

    /// 高考阅读完形最高频“熟词生义”内置离线速查字典（0 延迟、0 Token）
    static let examPolysemyDict: [String: (meaning: String, sample: String)] = [
        "address": ("v. 解决、处理；演讲", "We must address the problem of climate change immediately."),
        "cover": ("v. 报道；足够支付；覆盖；走过一段距离", "The reporter was sent to cover the international summit."),
        "digest": ("v. 理解、领会；n. 文摘", "Pause a moment to digest what the passage implies."),
        "observe": ("v. 遵守（规则）；庆祝（节日）；注意到", "All drivers should strictly observe the traffic regulations."),
        "deliver": ("v. 发表（演讲）；兑现（承诺）；接生", "She delivered an inspiring speech at the graduation ceremony."),
        "develop": ("v. 患（病）；冲洗（胶片）；养成（习惯）", "He developed a strong interest in physics during high school."),
        "course": ("n. 进程、航线；一道菜", "In the course of the experiment, the temperature rose sharply."),
        "desert": ("v. 抛弃、离弃", "Never desert your friends when they are in trouble."),
        "still": ("adj. 静止的、平静的", "Keep still while I take a photo of the blackboard."),
        "subject": ("adj. 易受……影响的；n. 实验对象", "The region is subject to frequent earthquakes."),
        "company": ("n. 陪伴、同伴", "I really appreciate your company during the long night study."),
        "fine": ("v. / n. 罚款", "Drivers who run a red light will be heavily fined."),
        "novel": ("adj. 新颖的、新奇的", "The scientist came up with a novel approach to the puzzle."),
        "project": ("v. 投影、预测、规划", "The data projects a steady rise in renewable energy."),
        "promise": ("v. 有希望、预示着", "Clear skies in the morning promise a sunny afternoon."),
        "reserve": ("v. 预订、保留；n. 自然保护区", "We visited a wildlife reserve to observe rare birds."),
        "run": ("v. 经营、管理；竞选；持续", "Her family has run a small bookstore for thirty years."),
        "save": ("prep. 除……之外；v. 节省、挽救", "Everyone was present save one student who was ill."),
        "season": ("v. 给……调味；n. 旺季", "Season the soup with a little salt before serving."),
        "stand": ("v. 忍受；位于；n. 货摊、立场", "I can't stand wasting time on meaningless worries."),
        "state": ("v. 陈述、说明；n. 状态", "Please state your main argument clearly in the first paragraph."),
        "strike": ("v. 突然想到；打动；罢工；敲响", "A brilliant idea suddenly struck me while reviewing mistakes."),
        "wear": ("v. 面带（表情）；留（胡须）；磨损", "She always wears a warm smile before entering the exam room."),
        "yield": ("v. 产生（收益/结果）；屈服、让路", "Consistent effort will eventually yield satisfying results.")
    ]

    private let storageKey = "todayos.realexam.vocab.v1"

    @State private var entries: [RealExamWordEntry] = []
    @State private var wordInput: String = ""
    @State private var meaningInput: String = ""
    @State private var sentenceInput: String = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var liveTextImage: UIImage?
    @State private var showReviewMode = false
    @State private var reviewIdx = 0
    @State private var revealMeaning = false

    private var dueEntries: [RealExamWordEntry] {
        let now = Date()
        return entries.filter { $0.nextReviewAt <= now }
    }

    var body: some View {
        LSPage(no: "WORD", en: "EXAM VOCAB", title: "真题踩坑生词本",
               subtitle: "只收阅读/完形里真正卡住你的熟词生义与原句，按遗忘曲线原句挖空复习。",
               sideTop: "待复 \(dueEntries.count)", sideBottom: "共 \(entries.count) 词", back: true) {

            // 1. 拍阅读卷或输入生词（自动查内置高考熟词生义库）
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack {
                        Text("录入刚踩坑的阅读生词")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Spacer()
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                            Label("照片划词", systemImage: "text.viewfinder")
                                .font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        TextField("输入单词（如 address / cover / strike）", text: $wordInput)
                            .font(DS.Typography.body)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(DS.Spacing.control)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            .onChange(of: wordInput) { _, val in
                                autoLookupPolysemy(val)
                            }

                        Button("查熟词生义") {
                            autoLookupPolysemy(wordInput)
                        }
                        .frame(minHeight: 42)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }

                    TextField("高考常考熟词生义释义", text: $meaningInput)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    TextField("真题原句（复习时自动挖空这个词）", text: $sentenceInput)
                        .font(DS.Typography.caption)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    Button("加入真题生词本（SM-2 遗忘曲线）") {
                        addEntry()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(LSButtonStyle(kind: .primary))
                    .disabled(wordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            // 2. 到期原句挖空复习卡片
            if !dueEntries.isEmpty {
                let item = dueEntries[reviewIdx % dueEntries.count]
                DSHeroCard(accent: DS.Palette.brass) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        HStack {
                            Text("今天该复习 · 原句语境回忆（\(dueEntries.count) 词到期）")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            Text("Lv.\(item.reviewLevel)")
                                .font(DS.Typography.tag)
                                .foregroundStyle(DS.Palette.text3)
                        }

                        Text(item.word)
                            .font(DS.Typography.display.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)

                        if !item.contextSentence.isEmpty {
                            Text(item.contextSentence)
                                .font(DS.Typography.reading)
                                .foregroundStyle(DS.Palette.text2)
                                .italic()
                        }

                        if revealMeaning {
                            Text("高考熟词生义：\(item.examMeaning)")
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.success)
                                .padding(DS.Spacing.control)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(DS.Palette.success.opacity(0.12))

                            HStack(spacing: DS.Spacing.sm) {
                                Button("忘了（明天再背）") {
                                    markReview(item: item, remembered: false)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .buttonStyle(LSButtonStyle(kind: .ghost))

                                Button("记住了（拉长间隔）") {
                                    markReview(item: item, remembered: true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .buttonStyle(LSButtonStyle(kind: .primary))
                            }
                        } else {
                            Button("先想一下在这句里的意思，点此核对") {
                                DSHaptics.tap()
                                revealMeaning = true
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                }
            }

            // 3. 高频熟词生义一键导入速览
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("高频高考熟词生义速览（点右侧 + 收进生词本）")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                    }
                    ForEach(Self.examPolysemyDict.keys.sorted().prefix(8), id: \.self) { key in
                        if let info = Self.examPolysemyDict[key] {
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(key)
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    Text(info.meaning)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.brass)
                                }
                                Spacer()
                                Button("+ 收录") {
                                    wordInput = key
                                    meaningInput = info.meaning
                                    sentenceInput = info.sample
                                    addEntry()
                                }
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.success)
                            }
                            .padding(.vertical, DS.Spacing.xs)
                        }
                    }
                }
            }
        }
        .onAppear { load() }
        .onChange(of: pickerItems) { _, items in
            guard let first = items.first else { return }
            Task {
                if let d = try? await first.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    liveTextImage = img
                }
                pickerItems = []
            }
        }
        .sheet(isPresented: Binding(get: { liveTextImage != nil }, set: { if !$0 { liveTextImage = nil } })) {
            if let img = liveTextImage {
                LiveTextCaptureSheet(image: img) { snippet in
                    let words = snippet.split(separator: " ")
                    if words.count == 1 {
                        wordInput = snippet
                        autoLookupPolysemy(snippet)
                    } else {
                        sentenceInput = snippet
                        if let hit = words.first(where: { Self.examPolysemyDict[String($0).lowercased().trimmingCharacters(in: .punctuationCharacters)] != nil }) {
                            let cleanW = String(hit).lowercased().trimmingCharacters(in: .punctuationCharacters)
                            wordInput = cleanW
                            autoLookupPolysemy(cleanW)
                        }
                    }
                }
                .environmentObject(store)
            }
        }
    }

    private func autoLookupPolysemy(_ raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = Self.examPolysemyDict[key] {
            meaningInput = hit.meaning
            if sentenceInput.isEmpty { sentenceInput = hit.sample }
        }
    }

    private func addEntry() {
        let w = wordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return }
        let m = meaningInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = RealExamWordEntry(
            id: UUID().uuidString.lowercased(),
            word: w,
            examMeaning: m.isEmpty ? "（请结合原句补充释义）" : m,
            contextSentence: sentenceInput.trimmingCharacters(in: .whitespacesAndNewlines),
            reviewLevel: 0,
            nextReviewAt: Date()
        )
        entries.removeAll { $0.word.lowercased() == w.lowercased() }
        entries.insert(entry, at: 0)
        persist()
        wordInput = ""; meaningInput = ""; sentenceInput = ""
        GlobalToastCenter.shared.show("已收录「\(w)」并纳入 SM-2 遗忘曲线")
    }

    private func markReview(item: RealExamWordEntry, remembered: Bool) {
        guard let idx = entries.firstIndex(where: { $0.id == item.id }) else { return }
        let intervals = [1, 2, 4, 7, 15, 30]
        if remembered {
            let nextLv = min(intervals.count - 1, entries[idx].reviewLevel + 1)
            entries[idx].reviewLevel = nextLv
            entries[idx].nextReviewAt = Calendar.current.date(byAdding: .day, value: intervals[nextLv], to: Date()) ?? Date()
            DSHaptics.success()
        } else {
            entries[idx].reviewLevel = 0
            entries[idx].nextReviewAt = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        }
        revealMeaning = false
        persist()
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: storageKey),
           let list = try? JSONDecoder().decode([RealExamWordEntry].self, from: d) {
            entries = list
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(d, forKey: storageKey)
        }
    }
}
