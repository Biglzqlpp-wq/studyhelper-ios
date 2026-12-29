import SwiftUI

struct DiarySection: View {
    @Binding var book: DiaryBook
    let selected: Date
    let calendar: Calendar
    let snapshot: String
    let select: (Date) -> Void
    @EnvironmentObject private var store: LocalStore
    @Environment(\.scenePhase) private var phase
    @State private var query = ""
    @State private var excerptPresented = false
    @State private var sharingNote: String?
    @FocusState private var writing: Bool

    private var key: String { EventDate.dayKey(selected) }
    private var value: DiaryDay { book.entries[key] ?? DiaryDay() }
    private var today: Bool { calendar.isDateInToday(selected) }

    private func field<T>(_ path: WritableKeyPath<DiaryDay, T>) -> Binding<T> {
        let owner = book.spaceID
        let date = key
        return Binding(
            get: { (book.entries[date] ?? DiaryDay())[keyPath: path] },
            set: { new in
                guard owner == store.spaceID, owner == book.spaceID else { return }
                var entry = book.entries[date] ?? DiaryDay()
                entry[keyPath: path] = new
                book.update(entry, day: date)
            }
        )
    }

    var body: some View {
        VStack(spacing: DS.Layout.gutter) {
            if let error = book.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(DS.Palette.danger)
            }
            if !book.readOnly && book.spaceID == store.spaceID {
                weather
                editor
            }
        }
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .onChange(of: selected) { _, _ in
            writing = false
            excerptPresented = false
            sharingNote = nil
        }
        .sheet(isPresented: $excerptPresented) {
            DiaryExcerptSheet(text: value.text, spaceID: book.spaceID) { note in
                sharingNote = note
            }
        }
    }

    private var weather: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    Text(today ? "今天的心情" : "当天的心情")
                        .font(.headline)
                    Spacer()
                    Text(key).font(.caption.monospacedDigit()).foregroundStyle(DS.Palette.text3)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.tight), count: 4), spacing: DS.Spacing.sm) {
                    ForEach(DiaryDay.choices, id: \.self) { mood in
                        let chosen = value.moods.contains(mood)
                        Button {
                            var next = value.moods
                            if chosen { next.removeAll { $0 == mood } }
                            else { next.append(mood) }
                            field(\.moods).wrappedValue = next
                        } label: {
                            Text(mood)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(chosen ? DS.Palette.onAccent : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(chosen ? DS.Palette.accent : DS.Palette.raised, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                rating("精力", \.energy, DS.Palette.active)
                rating("压力", \.pressure, DS.Palette.rust)
                TextField("影响心情的一件事", text: field(\.cause), axis: .vertical)
                    .lineLimit(1...4)
                    .focused($writing)
                    .padding(DS.Spacing.md)
                    .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: DS.Layout.inset))
                DiaryTrend(samples: book.trend(ending: min(selected, Date()), calendar: calendar))
            }
            .foregroundStyle(DS.Palette.text1)
        }
    }

    private func rating(_ label: String, _ path: WritableKeyPath<DiaryDay, Int?>, _ tint: Color) -> some View {
        let score = field(path)
        let position = Binding<Double>(get: { Double(score.wrappedValue ?? 5) },
                                       set: { score.wrappedValue = Int($0.rounded()) })
        return HStack(spacing: DS.Spacing.control) {
            Text(label).font(.subheadline.weight(.medium))
            Slider(value: position, in: 1...10, step: 1) { active in
                if !active && score.wrappedValue == nil { score.wrappedValue = 5 }
            }
            .tint(tint)
            .accessibilityLabel(label)
            .accessibilityValue(score.wrappedValue.map { "\($0) 分" } ?? "未记录")
            Button {
                score.wrappedValue = score.wrappedValue == nil ? 5 : nil
            } label: {
                Text(score.wrappedValue.map { "\($0)" } ?? "—")
                    .font(.headline.monospacedDigit())
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.13), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(score.wrappedValue == nil ? "记录\(label) 5 分" : "清除\(label)评分")
        }
    }

    private var editor: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    Text("私密日记").font(.headline)
                    Spacer()
                    Button(book.dirty ? "保存" : "完成") {
                        writing = false
                        book.persist()
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(!book.dirty && !writing)
                }
                Text("仅本机 · 未加密 · 不上传云端与 AI")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.text2)
                TextField("标题", text: field(\.title))
                    .font(.title3.weight(.semibold))
                    .focused($writing)
                TextField("写下想留给自己的话…", text: field(\.text), axis: .vertical)
                    .lineLimit(5...14)
                    .textFieldStyle(.plain)
                    .focused($writing)
                    .padding(DS.Spacing.md)
                    .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: DS.Layout.tile))
                HStack {
                    Text(snapshot).font(.caption).foregroundStyle(DS.Palette.text3)
                    Spacer(minLength: 0)
                    if !book.dirty && book.entries[key] != nil {
                        Image(systemName: "checkmark.circle").foregroundStyle(DS.Palette.success)
                            .accessibilityLabel("已保存到本机")
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack { editorActions }
                    VStack(alignment: .leading) { editorActions }
                }
                if let sharingNote { Text(sharingNote).font(.footnote).foregroundStyle(DS.Palette.text2) }
                Divider()
                history
            }
            .foregroundStyle(DS.Palette.text1)
        }
    }

    @ViewBuilder private var editorActions: some View {
        Button("插入学习快照") {
            let line = "\(key) · \(snapshot)"
            guard !value.text.components(separatedBy: "\n").contains(line) else { return }
            field(\.text).wrappedValue = value.text.isEmpty ? line : value.text + "\n" + line
        }
        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
        Button("摘录到学习圈草稿") {
            writing = false
            book.persist()
            excerptPresented = true
        }
        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
        .disabled(value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var history: some View {
        let dates = book.dates(matching: query)
        let earlier = dates.first { $0 < key }
        let later = dates.last { $0 > key }
        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Button("上一篇") { jump(earlier) }.disabled(earlier == nil)
                Spacer()
                Text("\(dates.count) 篇").font(.caption.monospacedDigit())
                Spacer()
                Button("下一篇") { jump(later) }.disabled(later == nil)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            TextField("在本机搜索日记", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($writing)
                .padding(DS.Spacing.control)
                .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: DS.Layout.inset))
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if dates.isEmpty { Text("没有匹配的日记").font(.footnote) }
                ForEach(dates.prefix(6), id: \.self) { date in
                    Button {
                        jump(date)
                    } label: {
                        HStack {
                            Text(date).monospacedDigit().foregroundStyle(DS.Palette.text3)
                            Text(book.entries[date]?.title ?? "").lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .frame(minHeight: 38)
                        .contentShape(Rectangle())
                    }
                    .font(.subheadline)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func jump(_ key: String?) {
        guard let key, let date = DiaryBook.date(key) else { return }
        writing = false
        book.persist()
        select(date)
    }
}

private struct DiaryTrend: View {
    let samples: [DiarySample]

    private var description: String {
        samples.compactMap { sample in
            guard sample.energy != nil || sample.pressure != nil else { return nil }
            let energy = sample.energy.map { "\($0)" } ?? "未记录"
            let pressure = sample.pressure.map { "\($0)" } ?? "未记录"
            return "\(sample.day)，精力 \(energy)，压力 \(pressure)"
        }.joined(separator: "。")
    }

    var body: some View {
        VStack(spacing: DS.Spacing.sm) {
            HStack {
                Text("近 14 天").font(.subheadline.weight(.semibold))
                Spacer()
                Text("● 精力").foregroundStyle(DS.Palette.active)
                Text("◆ 压力").foregroundStyle(DS.Palette.rust)
            }
            .font(.caption)
            Canvas { context, size in
                let h = max(size.height - 10, 1)
                let w = max(size.width - 12, 1)
                for level in [1, 5, 10] {
                    let y = 5 + h * CGFloat(10 - level) / 9
                    var line = Path()
                    line.move(to: CGPoint(x: 4, y: y))
                    line.addLine(to: CGPoint(x: size.width - 4, y: y))
                    context.stroke(line, with: .color(DS.Palette.separator), lineWidth: 1)
                }
                for pressure in [false, true] {
                    let color = pressure ? DS.Palette.rust : DS.Palette.active
                    var line = Path()
                    var joined = false
                    for (index, sample) in samples.enumerated() {
                        guard let score = pressure ? sample.pressure : sample.energy else {
                            joined = false
                            continue
                        }
                        let x = 6 + w * CGFloat(index) / 13
                        let y = 5 + h * CGFloat(10 - score) / 9
                        let point = CGPoint(x: x, y: y)
                        if joined { line.addLine(to: point) } else { line.move(to: point) }
                        joined = true
                        if pressure {
                            var diamond = Path()
                            diamond.move(to: CGPoint(x: x, y: y - 3))
                            diamond.addLine(to: CGPoint(x: x + 3, y: y))
                            diamond.addLine(to: CGPoint(x: x, y: y + 3))
                            diamond.addLine(to: CGPoint(x: x - 3, y: y))
                            diamond.closeSubpath()
                            context.fill(diamond, with: .color(color))
                        } else {
                            let dot = CGRect(x: x - 4, y: y - 4, width: 8, height: 8)
                            context.fill(Path(ellipseIn: dot), with: .color(color))
                        }
                    }
                    let stroke = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round,
                                             dash: pressure ? [4, 3] : [])
                    context.stroke(line, with: .color(color), style: stroke)
                }
            }
            .frame(height: 78)
            .overlay {
                if description.isEmpty {
                    Text("还没有评分").font(.footnote).foregroundStyle(DS.Palette.text3)
                }
            }
            HStack {
                Text(String(samples.first?.day.suffix(5) ?? ""))
                Spacer()
                Text(String(samples.last?.day.suffix(5) ?? ""))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(DS.Palette.text3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("近 14 天精力与压力")
        .accessibilityValue(description.isEmpty ? "还没有评分" : description)
    }
}

private struct DiaryExcerptSheet: View {
    let text: String
    let spaceID: String
    let finish: (String) -> Void
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var excerpt = ""
    @State private var confirm = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    Text("摘录内容").font(.headline)
                    TextField("手动输入，或点选下方的一段", text: $excerpt, axis: .vertical)
                        .lineLimit(3...8)
                        .padding(DS.Spacing.md)
                        .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: DS.Layout.inset))
                    if let error { Text(error).foregroundStyle(DS.Palette.danger) }
                    Text("从正文选一段").font(.subheadline.weight(.semibold))
                    ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                        Button {
                            excerpt = String(line)
                        } label: {
                            Text(String(line))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(DS.Spacing.md)
                                .background(DS.Palette.card, in: RoundedRectangle(cornerRadius: DS.Layout.inset))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .foregroundStyle(DS.Palette.text1)
                .padding(DS.Spacing.airy)
            }
            .privacySensitive()
            .background(DS.Palette.canvas)
            .navigationTitle("摘录到学习圈草稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("下一步") { confirm = true }
                        .disabled(excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("将选中的文字追加到本机草稿？", isPresented: $confirm, titleVisibility: .visible) {
                Button("追加到草稿") {
                    guard store.spaceID == spaceID,
                          MomentsStore.shared.appendExcerpt(excerpt, spaceID: spaceID) else {
                        error = "账号已变更，请回到原账号重新摘录。"
                        return
                    }
                    finish("已追加到学习圈文字草稿，尚未发布。")
                    dismiss()
                }
            } message: {
                Text("只复制上方的摘录内容。发布后，文字会随动态参与加密同步。")
            }
            .onChange(of: store.spaceID) { _, _ in dismiss() }
        }
    }
}
