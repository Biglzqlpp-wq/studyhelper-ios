import SwiftUI

/// 短期要求背的单词：粘贴录入、逐条删除。
/// 每行支持 `word|音标|词性|中文|例句`，也支持最简单的 `word 中文`。
struct ShortVocabSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let onSave: ([VocabWord]) -> Void
    @State private var words: [VocabWord]
    @State private var input = ""
    @State private var message = ""

    init(words: [VocabWord], onSave: @escaping ([VocabWord]) -> Void) {
        self.onSave = onSave
        _words = State(initialValue: words)
    }

    var body: some View {
        LSPage(no: "S", en: "SHORT LIST", title: "短期词表",
               subtitle: "老师临时要求背的词放这里，和高考篇目词分开计数。",
               sideTop: "\(words.count) 词",
               sideBottom: "自建词表") {
            Text("每行一条：`word|音标|词性|中文|例句`，音标、词性、例句可留空；也可以只写 `word 中文`。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text4)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            TextEditor(text: $input)
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundStyle(DS.Palette.text1)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 130)
                .padding(8)
                .background(DS.Palette.card3)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            Button {
                importWords()
            } label: {
                Text("解析并加入").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))

            if !message.isEmpty {
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }

            if !words.isEmpty {
                LSSection(index: "·", title: "已录入", trailing: "\(words.count) 词")
                DSCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(words) { word in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(word.word)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(DS.Palette.text1)
                                        if !word.phonetic.isEmpty {
                                            Text(word.phonetic)
                                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                                .foregroundStyle(DS.Palette.text5)
                                        }
                                    }
                                    Text(word.cn.isEmpty ? "释义待补" : word.cn)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text4)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Button {
                                    remove(word)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(DS.Palette.danger.opacity(0.85))
                                        .frame(width: 30, height: 30)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 6)
                            if let last = words.last, word.id != last.id {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
                            }
                        }
                    }
                }
            }

            Button {
                onSave(words)
                dismiss()
            } label: {
                Text("保存并返回").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func importWords() {
        let parsed = ShortVocabStore.parse(input)
        guard !parsed.isEmpty else {
            message = "没有解析到有效单词，检查一下每行是否至少是“单词 中文”。"
            return
        }
        let existing = Set(words.map { $0.word.lowercased() })
        let fresh = parsed.filter { !existing.contains($0.word.lowercased()) }
        guard !fresh.isEmpty else {
            message = "这些词已经在短期词表里了。"
            return
        }
        words.append(contentsOf: fresh)
        input = ""
        message = "已加入 \(fresh.count) 个词。"
        onSave(words)
    }

    private func remove(_ word: VocabWord) {
        words.removeAll { $0.id == word.id }
        message = "已删除 \(word.word)。"
        onSave(words)
    }
}
