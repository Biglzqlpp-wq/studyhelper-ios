import SwiftUI

/// 区域详情：大洲 → 国家下钻，自然四板块 + 人文四板块。
struct GeoRegionDetailView: View {
    let store: GeoDataStore
    let continent: GeoRegion
    @State private var country: GeoRegion?
    @Environment(\.dismiss) private var dismiss

    init(selection: GeoSelection, store: GeoDataStore) {
        self.store = store
        self.continent = selection.continent ?? selection.region
        _country = State(initialValue: selection.isCountry ? selection.region : nil)
    }

    var body: some View {
        ZStack {
            LSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    header
                    if let country {
                        regionBody(country, isCountry: true)
                    } else {
                        regionBody(continent, isCountry: false)
                        countryList
                    }
                }
                .padding(DS.Spacing.lg)
                .padding(.bottom, DS.Layout.section)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.sm) {
                LSTag(text: country == nil ? "CONTINENT" : "COUNTRY",
                      tone: country == nil ? .red : .cold)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("关闭")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text3)
                        .padding(.horizontal, DS.Spacing.control)
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay {
                            Rectangle().stroke(DS.Palette.hairline, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
            }

            Text(country?.name ?? continent.name)
                .font(DS.Typography.pageTitle)
                .foregroundStyle(DS.Palette.text1)

            Text(country?.en ?? continent.en ?? "")
                .font(DS.Typography.label)
                .tracking(2.2)
                .foregroundStyle(DS.Palette.text4)

            if country != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { self.country = nil }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Text("←")
                        Text("返回 \(continent.name)")
                    }
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.accentBright)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: DS.Spacing.md) {
                if let area = (country ?? continent).area {
                    meta("面积", area)
                }
                if let capital = country?.capital {
                    meta("首都", capital)
                }
            }

            if let keywords = (country ?? continent).keywords, !keywords.isEmpty {
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(keywords, id: \.self) { keyword in
                        Text(keyword)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.tight)
                            .padding(.vertical, DS.Spacing.xxs)
                            .overlay {
                                Rectangle().stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1)
                            }
                    }
                }
            }
        }
    }

    private func meta(_ label: String, _ value: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(DS.Palette.text4)
            Text(value)
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text2)
        }
    }

    // MARK: - 正文

    private func regionBody(_ region: GeoRegion, isCountry: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if let summary = region.summary, !summary.isEmpty {
                Text(summary)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "NATURAL / 自然", tag: isCountry ? "COUNTRY" : "CONTINENT")
                    sectionRow("地形", region.natural?.landform)
                    sectionRow("气候", region.natural?.climate)
                    sectionRow("水文", region.natural?.hydrology)
                    sectionRow("植被", region.natural?.vegetation)
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "HUMAN / 人文", tag: "2024")
                    sectionRow("人口", region.human?.population)
                    sectionRow("经济", region.human?.economy)
                    sectionRow("农业", region.human?.agriculture)
                    sectionRow("城市", region.human?.cities?.joined(separator: " · "))
                }
            }
        }
    }

    private func sectionRow(_ label: String, _ value: String?) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.control) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.4)
                .foregroundStyle(DS.Palette.text4)
                .frame(width: 36, alignment: .leading)
                .padding(.top, DS.Spacing.xxs)
            Text((value?.isEmpty == false ? value : nil) ?? "资料待补")
                .font(DS.Typography.body)
                .foregroundStyle(value?.isEmpty == false ? DS.Palette.text2 : DS.Palette.text4)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 国家列表

    private var countryList: some View {
        let countries = store.regionFile(forContinent: continent.id)?.countries ?? []
        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "03", title: "国家与地区", trailing: "\(countries.count)")
            if countries.isEmpty {
                Text("该大洲暂无国家条目。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text4)
            } else {
                ForEach(countries) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { country = item }
                    } label: {
                        HStack(spacing: DS.Spacing.control) {
                            Text(item.name)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            if let capital = item.capital {
                                Text(capital)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            Text("›")
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .padding(.vertical, DS.Spacing.sm)
                        .contentShape(Rectangle())
                        Rectangle().fill(DS.Palette.hairline).frame(height: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
