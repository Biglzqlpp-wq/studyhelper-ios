import SwiftUI

// MARK: - #10 考场作文外科手术改 3 句 + 换掉 2 个烂大街事例（在线 Node 3.0 优先 + 离线冷门高分库兜底）

struct EssayUpgradeSheet: View {
    @EnvironmentObject private var sync: SyncEngine

    struct SentenceUpgrade: Identifiable {
        let id = UUID()
        let original: String
        let upgraded: String
        let reason: String
    }

    struct ClicheReplace: Identifiable {
        let id = UUID()
        let cliche: String
        let theme: String
        let freshPerson: String
        let microParagraph80: String
    }

    @State private var essayText: String = ""
    @State private var upgrades: [SentenceUpgrade] = []
    @State private var replacements: [ClicheReplace] = []
    @State private var busy = false

    var body: some View {
        LSPage(no: "EDIT", en: "ESSAY 52+", title: "作文外科手术升格",
               subtitle: "不说空话评语：直接揪出 3 句大白话给 52+ 升格句，并把烂大街事例换成冷门高分人物 80 字微段。",
               sideTop: "SURGICAL", sideBottom: "52+ UP", back: true) {

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("粘贴或输入你的考场作文片段")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            if let first = items.first { essayText = first }
                        }
                        .labelStyle(.iconOnly)
                        .tint(DS.Palette.brass)
                    }
                    TextEditor(text: $essayText)
                        .font(DS.Typography.body)
                        .frame(height: 140)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }

            if !upgrades.isEmpty {
                LSSection(index: "01", title: "精准改写 3 句大白话", trailing: "\(upgrades.count) 句")
                VStack(spacing: DS.Spacing.control) {
                    ForEach(Array(upgrades.enumerated()), id: \.element.id) { idx, item in
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                Text("改句 #\(idx + 1) · \(item.reason)")
                                    .font(DS.Typography.small.weight(.bold))
                                    .foregroundStyle(DS.Palette.brass)
                                Text("原句：\(item.original)")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text3)
                                Text("升格：\(item.upgraded)")
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineSpacing(4)
                                Button("复制这句升格表达") {
                                    UIPasteboard.general.string = item.upgraded
                                    GlobalToastCenter.shared.show("已复制到剪贴板")
                                }
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.success)
                            }
                        }
                    }
                }
            }

            if !replacements.isEmpty {
                LSSection(index: "02", title: "替换老套事例 → 冷门高分人物微段", trailing: "\(replacements.count) 个")
                VStack(spacing: DS.Spacing.control) {
                    ForEach(replacements) { rep in
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                HStack {
                                    Text("替掉「\(rep.cliche)」")
                                        .font(DS.Typography.small.weight(.bold))
                                        .foregroundStyle(DS.Palette.warning)
                                    Spacer()
                                    Text(rep.theme)
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(DS.Palette.brass)
                                }
                                Text("改用：\(rep.freshPerson)")
                                    .font(DS.Typography.cardTitle)
                                    .foregroundStyle(DS.Palette.success)
                                Text(rep.microParagraph80)
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineSpacing(5)
                                Button("复制这段 80 字高分微段") {
                                    UIPasteboard.general.string = rep.microParagraph80
                                    GlobalToastCenter.shared.show("已复制高分事例微段")
                                }
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: busy ? "精准诊断改句中…" : "立即外科手术改 3 句 + 换事例",
                primaryIcon: "wand.and.stars",
                primaryDisabled: essayText.trimmingCharacters(in: .whitespacesAndNewlines).count < 12,
                primaryBusy: busy,
                primaryAction: { runUpgrade() }
            )
        }
    }

    private func runUpgrade() {
        busy = true
        Task {
            if let res = await TodayOSCoreMonitor.postJSON(
                path: "api/v3/practical/essay-upgrade",
                body: ["essayText": essayText],
                sync: sync,
                timeout: 6
            ),
               (res["ok"] as? Bool) == true {
                let rawU = (res["sentenceUpgrades"] as? [[String: Any]]) ?? []
                let rawR = (res["clicheReplaced"] as? [[String: Any]]) ?? []
                upgrades = rawU.map {
                    SentenceUpgrade(
                        original: ($0["original"] as? String) ?? "",
                        upgraded: ($0["upgraded"] as? String) ?? "",
                        reason: ($0["reason"] as? String) ?? ""
                    )
                }
                replacements = rawR.map {
                    ClicheReplace(
                        cliche: ($0["cliche"] as? String) ?? "",
                        theme: ($0["theme"] as? String) ?? "",
                        freshPerson: ($0["freshPerson"] as? String) ?? "",
                        microParagraph80: ($0["microParagraph80"] as? String) ?? ""
                    )
                }
            } else {
                runLocalFallback()
            }
            busy = false
        }
    }

    private func runLocalFallback() {
        let sents = essayText
            .components(separatedBy: CharacterSet(charactersIn: "。！？\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 6 }

        upgrades = Array(sents.prefix(3)).map { s in
            let up = s
                .replacingOccurrences(of: "我觉得", with: "观诸时代演进，")
                .replacingOccurrences(of: "我认为", with: "深究其理，")
                .replacingOccurrences(of: "非常重要", with: "犹如压舱之石，关乎行稳致远")
                .replacingOccurrences(of: "很重要", with: "堪称破局立身之根基")
                .replacingOccurrences(of: "所以我们要", with: "置身此境，当代青年更当以此为鉴，")
            let finalText = up == s ? "诚然，\(s)；然而唯有将其置于更阔大的时代坐标中审视，方能见微知著。" : (up + "。")
            return SentenceUpgrade(original: s, upgraded: finalText, reason: "去口语套话 + 注入思辨层次感")
        }

        replacements = [
            ClicheReplace(
                cliche: essayText.contains("爱因斯坦") ? "爱因斯坦" : "爱因斯坦/司马迁（高频撞车）",
                theme: "坚守与革新",
                freshPerson: "樊锦诗（敦煌数字供养人）",
                microParagraph80: "“敦煌女儿”樊锦诗在大漠风沙中守望六十载，面对壁画不可逆的褪色，她率先推动“数字敦煌”毫米级采集，让千年藻井在数字时代永生——真正的坚守从不是墨守成规，而是以革新护佑永恒。"
            ),
            ClicheReplace(
                cliche: essayText.contains("马云") ? "马云" : "马云/居里夫人（高频撞车）",
                theme: "沉潜与担当",
                freshPerson: "南仁东（中国天眼 FAST 总工程师）",
                microParagraph80: "为了给“中国天眼”选址，南仁东拄着竹竿在贵州喀斯特洼地跋涉十二年，踏遍三百余个窝凼。当巨镜在大山深处睁开凝望宇宙的瞳孔，人们看到的不仅是工程奇迹，更是以肉身丈量星辰的浪漫。"
            )
        ]
    }
}
