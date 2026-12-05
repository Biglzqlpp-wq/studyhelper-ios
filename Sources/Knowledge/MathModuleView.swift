import SwiftUI

// MARK: - 数学模块化复习工作台（iOS 原生视图，共用服务端 /api/math-module/*）

struct MathModuleCatalogResp: Decodable {
    let ok: Bool
    let catalog: [MathBook]
    let progress: [String: MathTopicProgress]?
}

struct MathBook: Decodable, Identifiable {
    let id: String
    let name: String
    let units: [MathUnit]
}

struct MathUnit: Decodable, Identifiable {
    let id: String
    let name: String
    let topics: [MathTopicItem]
}

struct MathTopicItem: Decodable, Identifiable {
    let id: String
    let name: String
    let links: [String]
}

struct MathTopicProgress: Decodable {
    let topicId: String
    let score150: Int
    let lowPct: Int
    let midPct: Int
    let highPct: Int
    let reached: Bool
    let status: String
}

struct MathModuleView: View {
    let serverBaseURL: String
    let user: String
    let token: String

    @State private var catalog: [MathBook] = []
    @State private var progress: [String: MathTopicProgress] = [:]
    @State private var selectedBookIdx = 0
    @State private var selectedUnitIdx = 0
    @State private var selectedTopicIdx = 0
    @State private var mode = 2 // 1低 2中 3高
    @State private var statusMessage = ""
    @State private var isLoading = false

    private let accentRed = Color(red: 0.784, green: 0.063, blue: 0.180)
    private let bgDark = Color(red: 0.031, green: 0.035, blue: 0.039)
    private let panelDark = Color(red: 0.055, green: 0.059, blue: 0.067)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerCard
                    catalogPickerSection
                    modeSelectorSection
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundColor(Color(red: 1.0, green: 0.72, blue: 0.76))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(panelDark)
                            .overlay(Rectangle().stroke(accentRed.opacity(0.6), lineWidth: 1))
                    }
                    enterButton
                }
                .padding(16)
            }
            .background(bgDark.ignoresSafeArea())
            .navigationTitle("数学专题模块")
            .navigationBarTitleDisplayMode(.inline)
            .task { await loadCatalog() }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(accentRed)
                    .frame(width: 8, height: 8)
                    .rotationEffect(.degrees(45))
                Text("MATH MODULE · 专题目录")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 0.91, green: 0.78, blue: 0.42))
            }
            Text("选择书目 / 单元 / 知识点与讲解等级（纯知识讲完后再出题，客观分档评价）")
                .font(.footnote)
                .foregroundColor(.gray)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panelDark)
        .overlay(Rectangle().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private var catalogPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("01 / 教材目录与专题")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(Color(red: 0.56, green: 0.70, blue: 0.85))

            if catalog.indices.contains(selectedBookIdx) {
                Picker("教材书目", selection: $selectedBookIdx) {
                    ForEach(catalog.indices, id: \.self) { idx in
                        Text(catalog[idx].name).tag(idx)
                    }
                }
                .pickerStyle(.segmented)

                let units = catalog[selectedBookIdx].units
                if units.indices.contains(selectedUnitIdx) {
                    Picker("单元", selection: $selectedUnitIdx) {
                        ForEach(units.indices, id: \.self) { idx in
                            Text(units[idx].name).tag(idx)
                        }
                    }
                    .pickerStyle(.menu)

                    let topics = units[selectedUnitIdx].topics
                    ForEach(topics.indices, id: \.self) { idx in
                        let t = topics[idx]
                        let prog = progress[t.id]
                        Button {
                            selectedTopicIdx = idx
                        } label: {
                            HStack {
                                Text(t.name)
                                    .foregroundColor(.white)
                                    .fontWeight(selectedTopicIdx == idx ? .bold : .regular)
                                Spacer()
                                if let p = prog {
                                    Text("低\(p.lowPct)% 中\(p.midPct)% 高\(p.highPct)% · \(p.score150)分")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(p.reached ? Color(red: 0.91, green: 0.78, blue: 0.42) : Color(red: 1.0, green: 0.72, blue: 0.76))
                                } else {
                                    Text("未开始")
                                        .font(.caption2)
                                        .foregroundColor(.gray)
                                }
                            }
                            .padding(10)
                            .background(selectedTopicIdx == idx ? accentRed.opacity(0.18) : Color.black.opacity(0.4))
                            .overlay(Rectangle().stroke(selectedTopicIdx == idx ? accentRed : Color.white.opacity(0.1), lineWidth: 1))
                        }
                    }
                }
            } else if isLoading {
                ProgressView("加载教材目录...")
                    .tint(accentRed)
            }
        }
        .padding(14)
        .background(panelDark)
        .overlay(Rectangle().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private var modeSelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("02 / 等级分级（影响讲解侧重点与 Step 3 高阶深度）")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(Color(red: 0.56, green: 0.70, blue: 0.85))

            Picker("讲解分级", selection: $mode) {
                Text("1 低 · 基础").tag(1)
                Text("2 中 · 通法").tag(2)
                Text("3 高 · 压轴").tag(3)
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(panelDark)
        .overlay(Rectangle().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private var enterButton: some View {
        let base = serverBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let topicId = currentTopicId()
        let webURLString = "\(base)/math-module.html?u=\(user)&token=\(token)&topic=\(topicId)&mode=\(mode)"
        return Link(destination: URL(string: webURLString) ?? URL(string: base)!) {
            Text("进入第二页 · 知识点概览与详解 →")
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(accentRed)
        }
    }

    private func currentTopicId() -> String {
        guard catalog.indices.contains(selectedBookIdx),
              catalog[selectedBookIdx].units.indices.contains(selectedUnitIdx),
              catalog[selectedBookIdx].units[selectedUnitIdx].topics.indices.contains(selectedTopicIdx) else {
            return "offset"
        }
        return catalog[selectedBookIdx].units[selectedUnitIdx].topics[selectedTopicIdx].id
    }

    private func loadCatalog() async {
        isLoading = true
        defer { isLoading = false }
        let base = serverBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/math-module/catalog?u=\(user)&token=\(token)") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(MathModuleCatalogResp.self, from: data)
            if decoded.ok {
                catalog = decoded.catalog
                progress = decoded.progress ?? [:]
            }
        } catch {
            statusMessage = "目录同步失败：\(error.localizedDescription)"
        }
    }
}
