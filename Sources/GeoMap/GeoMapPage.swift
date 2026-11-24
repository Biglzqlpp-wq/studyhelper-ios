import SwiftUI

/// 地理地图主页面：3D 地球 + 图层栏 + 月份轴 + 区域详情。
/// P0：地球骨架、经纬度拾取、六层数据读取链路、洋流渲染。
struct GeoMapPage: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: GeoDataStore
    @State private var visibleLayers: Set<String>
    @State private var month = 7
    @State private var selection: GeoSelection?
    @State private var pickCoordinate: GeoCoordinate?
    @State private var pickLabel = "拖动旋转 · 双指缩放 · 轻点区域"
    @State private var notice: String?

    init() {
        let store = GeoDataStore()
        _store = StateObject(wrappedValue: store)
        _visibleLayers = State(initialValue: store.defaultLayerIDs)
    }

    var body: some View {
        ZStack {
            LSBackground()
            VStack(alignment: .leading, spacing: 10) {
                topBar
                LSPageHeader(no: "14",
                             en: "GEO MAP",
                             title: "地理地图",
                             subtitle: "3D 地球 · 洋流 / 气压带 / 季风 / 气候 / 降水 / 日照",
                             sideTop: "3D",
                             sideBottom: "OFFLINE")
                globeCard
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        layerBar
                        timeline
                        legend
                        infoCard
                    }
                    .padding(.bottom, 18)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selection) { selected in
            GeoRegionDetailView(selection: selected, store: store)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Text("←")
                        .font(DS.Typography.body)
                    Text("BACK")
                        .font(DS.Typography.label)
                        .tracking(1.6)
                }
                .foregroundStyle(DS.Palette.text3)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay {
                    Rectangle().stroke(DS.Palette.hairline, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Text("\(store.continentCount) CONTINENTS · \(store.countryCount) COUNTRIES")
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(DS.Palette.text4)
        }
    }

    // MARK: - 地球

    private var globeCard: some View {
        DSCard(padding: 0) {
            ZStack {
                RadialGradient(colors: [Color(hex: 0x0E1A24), DS.Palette.void],
                               center: .center,
                               startRadius: 18,
                               endRadius: 280)

                GlobeSceneView(land: store.land,
                               currents: store.currents,
                               visibleLayers: visibleLayers,
                               month: month,
                               cameraDistance: store.manifest?.earth?.initialCameraDistance ?? 3.1,
                               onPick: handlePick)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack {
                    HStack {
                        Text(pickCoordinate?.formatted ?? "— —")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        HStack(spacing: 5) {
                            Circle()
                                .fill(DS.Palette.accent)
                                .frame(width: 4, height: 4)
                            Text("LIVE")
                                .font(DS.Typography.label)
                                .tracking(1.5)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }

                    // 数据读取失败时直接把原因摆在球面上，不留一块无法解释的黑屏。
                    if let error = store.errors.first {
                        Text("数据：\(error)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.rust)
                            .lineLimit(1)
                    }

                    Spacer()
                    HStack {
                        Text(pickLabel)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                        Spacer()
                        Text("DRAG · PINCH · TAP")
                            .font(DS.Typography.label)
                            .tracking(1.2)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
                .padding(10)
                .allowsHitTesting(false)
            }
            .frame(height: 330)
        }
    }

    // MARK: - 图层栏

    private var layerBar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("LAYERS / 图层")
                    .font(DS.Typography.label)
                    .tracking(1.8)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                Text("\(visibleLayers.count) ACTIVE")
                    .font(DS.Typography.label)
                    .tracking(1.2)
                    .foregroundStyle(DS.Palette.text4)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.layerRefs) { ref in
                        let active = visibleLayers.contains(ref.id)
                        Button {
                            toggle(ref)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(active ? DS.Palette.accent : DS.Palette.text4)
                                    .frame(width: 5, height: 5)
                                Text(ref.title)
                                    .font(DS.Typography.caption)
                                if ref.id != "currents" {
                                    Text("DATA")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text4)
                                }
                            }
                            .foregroundStyle(active ? DS.Palette.text1 : DS.Palette.text3)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(active ? DS.Palette.accentSoft : DS.Palette.card)
                            .overlay {
                                Rectangle()
                                    .stroke(active ? DS.Palette.accent.opacity(0.55) : DS.Palette.hairline,
                                            lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 月份轴

    private var timeline: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SEASON / 月份")
                        .font(DS.Typography.label)
                        .tracking(1.6)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Text("\(month) 月 · \(seasonName(month))")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text2)
                }

                Slider(value: Binding(get: { Double(month) },
                                      set: { month = Int($0.rounded()) }),
                       in: 1...12,
                       step: 1)
                    .tint(DS.Palette.accent)

                HStack {
                    ForEach([1, 4, 7, 10, 12], id: \.self) { value in
                        Text("\(value)")
                            .font(DS.Typography.label)
                            .foregroundStyle(month == value ? DS.Palette.brass : DS.Palette.text4)
                        if value != 12 { Spacer() }
                    }
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendDot(color: Color(hex: 0xFF5A4E), text: "暖流")
            legendDot(color: Color(hex: 0x6FA8FF), text: "寒流")
            Spacer()
            Text("\(store.loadedLayerCount)/\(max(store.layerRefs.count, 1)) DATA")
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(store.errors.isEmpty ? DS.Palette.text4 : DS.Palette.rust)
        }
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
        }
    }

    // MARK: - 状态卡

    private var infoCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 8) {
                LSCardHeader(kicker: "P0 / GLOBE SKELETON", tag: "SCENEKIT")

                Text("地球可拖动旋转、双指缩放；轻点球面按经纬度拾取大洲或国家。当前已渲染洋流层，其余五层的数据文件已打通读取，渲染在 P1–P2 接入。")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)

                HStack(spacing: 16) {
                    stat("LAYERS", "\(store.loadedLayerCount)/\(store.layerRefs.count)")
                    stat("CURRENTS", "\(store.currents.count)")
                    stat("CONTINENTS", "\(store.continentCount)")
                    stat("COUNTRIES", "\(store.countryCount)")
                }

                if let notice {
                    Text(notice)
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.brass)
                }

                if let error = store.errors.first {
                    Text("数据问题：\(error)")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.rust)
                        .lineLimit(2)
                }

                Text(store.dataNote)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(DS.Typography.numericSmall)
                .foregroundStyle(DS.Palette.text1)
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(DS.Palette.text4)
        }
    }

    // MARK: - 交互

    private func toggle(_ ref: GeoLayerRef) {
        if visibleLayers.contains(ref.id) {
            visibleLayers.remove(ref.id)
        } else {
            visibleLayers.insert(ref.id)
            if ref.id != "currents" {
                let count = store.layerCounts[ref.id] ?? 0
                let text = "\(ref.title)：已读取 \(count) 条数据，渲染在 P1–P2 接入。"
                notice = text
                // 图层栏在地球下方，先把反馈打到球面底部，避免以为点击没生效。
                pickLabel = text
            }
        }
    }

    private func handlePick(_ coordinate: GeoCoordinate) {
        pickCoordinate = coordinate
        guard let match = GeoRegionLookup.selection(at: coordinate, store: store) else {
            pickLabel = "\(coordinate.formatted) · 海洋 / 未匹配"
            notice = "该点不在已录入的陆地范围内。可拖动地球到目标区域再试。"
            return
        }
        if let continent = match.continent {
            pickLabel = "\(continent.name) / \(match.region.name)"
        } else {
            pickLabel = match.region.name
        }
        notice = nil
        selection = match
    }

    private func seasonName(_ month: Int) -> String {
        switch month {
        case 12, 1, 2: return "北半球冬季"
        case 3, 4, 5: return "北半球春季"
        case 6, 7, 8: return "北半球夏季"
        default: return "北半球秋季"
        }
    }
}
