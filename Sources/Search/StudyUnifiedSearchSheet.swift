import CoreSpotlight
import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

// MARK: - #15 CoreSpotlight 主屏下拉全局搜公式与高频错因（严禁索引 E2EE 私密数据！）

@MainActor
enum StudySpotlightIndexer {
    static let domainID = "asia.fxerly.studyhelper.public-study"

    static let corePublicEntries: [(id: String, subject: String, title: String, content: String, keywords: [String])] = [
        ("formula-cauchy", "数学", "柯西不等式", "(a²+b²)(c²+d²) ≥ (ac+bd)²，取等条件 ad = bc", ["柯西", "不等式", "数学", "最值"]),
        ("formula-conic-line", "数学", "圆锥曲线设直线 x = my + t", "过 x 轴定点优先设 x = my + t 避免斜率不存在漏讨论，联立必验 Δ > 0", ["圆锥曲线", "椭圆", "双曲线", "斜率"]),
        ("formula-domain", "数学", "定义域优先铁律", "对数真数 > 0、分母 ≠ 0、偶次根式 ≥ 0，求导与化简前第一步写定义域", ["定义域", "导数", "对数"]),
        ("formula-lorentz", "物理", "带电粒子磁场半径 R = mv/(qB)", "周期 T = 2πm/(qB) 与速度无关；找圆心：作速度垂线 + 弦中垂线", ["洛伦兹力", "磁场", "半径", "物理"]),
        ("formula-kinetic", "物理", "动能定理避坑", "合外力做功 = ΔEk；滑动摩擦力做功看路程，静摩擦力也可做功", ["动能定理", "受力", "摩擦力", "物理"]),
        ("formula-ionic", "化学", "离子方程式拆分规则", "强酸强碱可溶盐拆；弱酸弱碱、沉淀、气体、氧化物、单质绝不拆", ["离子方程式", "化学", "拆分"]),
        ("formula-nonfinite", "英语", "英语非谓语动词口诀", "先看句中有无谓语：主动用 doing，被动用 done，目的将来用 to do", ["非谓语", "语法填空", "英语"])
    ]

    /// 仅把非密文学习公式与高频失因警钟写入系统 Spotlight，绝不写入成绩/作文/E2EE 私密内容。
    static func refreshPublicIndex() {
        var items: [CSSearchableItem] = []

        for entry in corePublicEntries {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = "[\(entry.subject)] \(entry.title)"
            attr.contentDescription = entry.content
            attr.keywords = entry.keywords
            items.append(CSSearchableItem(
                uniqueIdentifier: "studyhelper://search?q=\(entry.title)",
                domainIdentifier: domainID,
                attributeSet: attr
            ))
        }

        let reasons = ExamReviewV3Store.shared.topRecentReasons(limit: 5)
        for r in reasons {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = "高频失因警钟：\(r.tag)"
            attr.contentDescription = "近期考后复盘出现 \(r.count) 次，点开查看对应短卷与急救提示。"
            attr.keywords = [r.tag, "错因", "复盘", "考前急救"]
            items.append(CSSearchableItem(
                uniqueIdentifier: "studyhelper://search?q=\(r.tag)",
                domainIdentifier: domainID,
                attributeSet: attr
            ))
        }

        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainID]) { _ in
            CSSearchableIndex.default().indexSearchableItems(items, completionHandler: nil)
        }
    }
}

// MARK: - #5 双源统一秒搜（非密文学习库 + Face ID 解锁后端侧 E2EE 内存检索）

struct UnifiedSearchHit: Identifiable, Equatable {
    let id: String
    let sourceLabel: String
    let title: String
    let snippet: String
    let subject: String
    let isPrivateLocal: Bool
}

struct StudyUnifiedSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    let initialQuery: String

    @State private var query: String = ""
    @State private var publicHits: [UnifiedSearchHit] = []
    @State private var privateHits: [UnifiedSearchHit] = []
    @State private var searching = false
    @State private var e2eeUnlockedForSearch = false
    @State private var searchSourceTag = "READY"

    var body: some View {
        NavigationStack {
            LSPage(no: "FIND", en: "SEARCH V3", title: "双源统一秒搜",
                   subtitle: "非密文学习库（approved 门禁）与端侧 E2EE 私密库严格隔离、分组展示。",
                   sideTop: searchSourceTag, sideBottom: e2eeUnlockedForSearch ? "E2EE ON" : "LOCKED", back: false) {

                // 搜索框 + 免弹窗 PasteButton
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack(spacing: DS.Spacing.sm) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(DS.Palette.brass)
                            TextField("输入公式、考点、错因，如「柯西」「导数」「受力」", text: $query)
                                .font(DS.Typography.body)
                                .submitLabel(.search)
                                .onSubmit { performSearch() }
                            PasteButton(payloadType: String.self) { items in
                                if let first = items.first?.trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty {
                                    query = first
                                    performSearch()
                                }
                            }
                            .labelStyle(.iconOnly)
                            .tint(DS.Palette.brass)
                        }
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        HStack(spacing: DS.Spacing.sm) {
                            Button(searching ? "检索中…" : "立即双源秒搜") {
                                performSearch()
                            }
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                            .disabled(searching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button {
                                unlockPrivateSearchWithFaceID()
                            } label: {
                                Label(e2eeUnlockedForSearch ? "私密库已解锁" : "Face ID 搜私密", systemImage: e2eeUnlockedForSearch ? "lock.open.fill" : "faceid")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(minHeight: 42)
                                    .padding(.horizontal, DS.Spacing.control)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }

                // 分组 1：非密文学习库
                LSSection(index: "01", title: "学习库结果（非密文 · approved 门禁）", trailing: "\(publicHits.count)")
                if publicHits.isEmpty {
                    DSCard(padding: DS.Spacing.md) {
                        Text(query.isEmpty ? "试试输入「柯西」「导数」「动能定理」或「定义域」。主屏下拉 Spotlight 也能直接搜！" : "暂无匹配学习库条目，换个关键词试试。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                } else {
                    VStack(spacing: DS.Spacing.sm) {
                        ForEach(publicHits) { hit in
                            hitCard(hit)
                        }
                    }
                }

                // 分组 2：端侧 E2EE 私密本地库（严禁上传服务端）
                LSSection(index: "02", title: "端侧私密本地库（Face ID 内存检索，明文不离机）", trailing: e2eeUnlockedForSearch ? "\(privateHits.count)" : "LOCKED")
                if !e2eeUnlockedForSearch {
                    DSCard(padding: DS.Spacing.md) {
                        HStack {
                            Image(systemName: "lock.shield")
                                .foregroundStyle(DS.Palette.brass)
                            Text("私密笔记、个人考后记录与 E2EE 数据默认隔离；点上方「Face ID 搜私密」仅在本机内存检索。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                    }
                } else if privateHits.isEmpty {
                    DSCard(padding: DS.Spacing.md) {
                        Text("本机私密库中暂无与「\(query)」匹配的内容。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                } else {
                    VStack(spacing: DS.Spacing.sm) {
                        ForEach(privateHits) { hit in
                            hitCard(hit)
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .studyToneColorScheme()
        .onAppear {
            if !initialQuery.isEmpty && query.isEmpty {
                query = initialQuery
                performSearch()
            }
        }
    }

    private func hitCard(_ hit: UnifiedSearchHit) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack {
                    Text(hit.sourceLabel)
                        .font(DS.Typography.tag)
                        .foregroundStyle(hit.isPrivateLocal ? DS.Palette.warning : DS.Palette.success)
                    Spacer()
                    Text(hit.subject)
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text3)
                }
                Text(hit.title)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text1)
                Text(hit.snippet)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
                    .lineLimit(3)
            }
        }
    }

    private func unlockPrivateSearchWithFaceID() {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) {
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁本机端侧私密学习检索（明文仅留本机内存）") { ok, _ in
                Task { @MainActor in
                    if ok {
                        e2eeUnlockedForSearch = true
                        GlobalToastCenter.shared.show("已解锁端侧私密检索（绝不上传服务端）")
                        if !query.isEmpty { performSearch() }
                    } else {
                        GlobalToastCenter.shared.show("未通过验证，私密库保持隔离", isError: true)
                    }
                }
            }
        } else {
            // 模拟器或未设锁屏密码设备温和放行
            e2eeUnlockedForSearch = true
            if !query.isEmpty { performSearch() }
        }
    }

    private func performSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        let normQ = normalizeMathQuery(q)

        Task {
            var pub: [UnifiedSearchHit] = []

            // 1. 在线调电脑端 /api/v3/search/study（中文 bigram + 数学公式归一化，approved 硬门禁）
            if let res = await TodayOSCoreMonitor.getJSON(
                path: "api/v3/search/study",
                query: [URLQueryItem(name: "q", value: q)],
                sync: sync
            ),
               (res["ok"] as? Bool) == true,
               let rawHits = res["results"] as? [[String: Any]] {
                searchSourceTag = "PC V3"
                for row in rawHits.prefix(15) {
                    pub.append(UnifiedSearchHit(
                        id: (row["id"] as? String) ?? UUID().uuidString,
                        sourceLabel: "电脑学习库 · \((row["source"] as? String) ?? "approved")",
                        title: (row["title"] as? String) ?? "学习条目",
                        snippet: (row["snippet"] as? String) ?? "",
                        subject: (row["subject"] as? String) ?? "综合",
                        isPrivateLocal: false
                    ))
                }
            } else {
                searchSourceTag = "LOCAL"
            }

            // 2. 合并本机离线公式库与内嵌 301 道已审 LocalExamBank（保证离线 100% 有结果）
            for entry in StudySpotlightIndexer.corePublicEntries {
                let hay = normalizeMathQuery(entry.title + " " + entry.content + " " + entry.keywords.joined(separator: " "))
                if matchesBigramOrSubstr(query: normQ, target: hay) {
                    pub.append(UnifiedSearchHit(
                        id: "pub-\(entry.id)",
                        sourceLabel: "本机高频公式",
                        title: entry.title,
                        snippet: entry.content,
                        subject: entry.subject,
                        isPrivateLocal: false
                    ))
                }
            }

            let bank = LocalExamBank.shared
            for qItem in bank.allQuestions() {
                let hay = normalizeMathQuery(qItem.stem + " " + qItem.knowledge.joined(separator: " ") + " " + (qItem.analysis ?? ""))
                if matchesBigramOrSubstr(query: normQ, target: hay) {
                    pub.append(UnifiedSearchHit(
                        id: "bank-\(qItem.id)",
                        sourceLabel: "本机已审题库",
                        title: qItem.knowledge.first ?? qItem.typeLabel,
                        snippet: qItem.stem,
                        subject: qItem.subject ?? "综合",
                        isPrivateLocal: false
                    ))
                    if pub.count >= 18 { break }
                }
            }

            // 3. 端侧私密库检索（仅 Face ID 解锁后执行，绝不上传服务端）
            var priv: [UnifiedSearchHit] = []
            if e2eeUnlockedForSearch {
                let notes = store.rawValue(forKey: "笔记") as? [[String: Any]] ?? []
                for n in notes {
                    let title = (n["title"] as? String) ?? "本地笔记"
                    let content = (n["content"] as? String) ?? ""
                    if matchesBigramOrSubstr(query: normQ, target: normalizeMathQuery(title + " " + content)) {
                        priv.append(UnifiedSearchHit(
                            id: "note-\((n["id"] as? String) ?? UUID().uuidString)",
                            sourceLabel: "本机私密笔记",
                            title: title,
                            snippet: content,
                            subject: "笔记",
                            isPrivateLocal: true
                        ))
                    }
                }
                for sess in ExamReviewV3Store.shared.sessions {
                    for e in sess.entries {
                        let hay = normalizeMathQuery(e.knowledgeTag + " " + e.editedText + " " + e.reasons.map(\.rawValue).joined(separator: " "))
                        if matchesBigramOrSubstr(query: normQ, target: hay) {
                            priv.append(UnifiedSearchHit(
                                id: "rev-\(e.id)",
                                sourceLabel: "个人考后复盘",
                                title: "\(sess.title) · \(e.questionNo)",
                                snippet: e.editedText.isEmpty ? e.reasons.map(\.rawValue).joined(separator: " / ") : e.editedText,
                                subject: sess.subject,
                                isPrivateLocal: true
                            ))
                        }
                    }
                }
                for item in InboxStore.items(store: store) {
                    if matchesBigramOrSubstr(query: normQ, target: normalizeMathQuery(item.text)) {
                        priv.append(UnifiedSearchHit(
                            id: "inbox-\(item.id)",
                            sourceLabel: "闪电收件箱",
                            title: "待分流灵感",
                            snippet: item.text,
                            subject: "收件箱",
                            isPrivateLocal: true
                        ))
                    }
                }
            }

            publicHits = pub
            privateHits = priv
            searching = false
        }
    }

    private func normalizeMathQuery(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "²", with: "^2")
            .replacingOccurrences(of: "≥", with: ">=")
            .replacingOccurrences(of: "≤", with: "<=")
            .replacingOccurrences(of: "≠", with: "!=")
            .replacingOccurrences(of: " ", with: "")
    }

    private func matchesBigramOrSubstr(query: String, target: String) -> Bool {
        if target.contains(query) { return true }
        let chars = Array(query)
        guard chars.count >= 2 else { return false }
        var matched = 0
        let total = chars.count - 1
        for i in 0..<total {
            let bg = String([chars[i], chars[i + 1]])
            if target.contains(bg) { matched += 1 }
        }
        return Double(matched) / Double(max(1, total)) >= 0.55
    }
}
