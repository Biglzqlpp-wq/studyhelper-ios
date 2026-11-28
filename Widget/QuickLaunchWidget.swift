import SwiftUI
import WidgetKit

/// 桌面 QR 启动卡：把固定流程二维码放到主屏 / StandBy，也能点按钮直接进入。
struct QuickLaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperQuickLaunch", provider: QuickLaunchProvider()) { entry in
            QuickLaunchView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("二维码启动")
        .description("数学 25 分钟、英语默写、今日错题、每日三题；扫码或点按直接进入。")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct QuickLaunchEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct QuickLaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickLaunchEntry {
        QuickLaunchEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (QuickLaunchEntry) -> Void) {
        completion(QuickLaunchEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickLaunchEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [QuickLaunchEntry(date: now, snapshot: WidgetSnapshotStore.load())],
                            policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

private struct QuickLaunchView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    private let primary = SystemDeepLink.math25
    private let secondary: [SystemDeepLink] = [.dictation, .mistakes, .daily3, .review]

    var body: some View {
        Group {
            if family == .systemLarge {
                large
            } else {
                medium
            }
        }
        .foregroundStyle(WidgetSystemColor.text1)
        .containerBackground(WidgetSystemColor.background, for: .widget)
        .widgetURL(SystemDeepLink.qr.url)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 5) {
                WidgetQRImage(link: primary, size: 96)
                Text(primary.title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WidgetSystemColor.text2)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    WidgetSectionLabel(text: "SCAN / 扫码即进")
                    Spacer(minLength: 0)
                    Text("TODAY \(snapshot.todayDone)/\(snapshot.todayTotal)")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetSystemColor.accent)
                }
                ForEach(secondary.prefix(3)) { link in
                    Link(destination: link.url) {
                        HStack(spacing: 5) {
                            Image(systemName: link.icon)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(WidgetSystemColor.accent)
                                .frame(width: 14)
                            Text(link.title)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(WidgetSystemColor.text2)
                            Spacer(minLength: 0)
                            Text("›")
                                .font(.system(size: 10))
                                .foregroundStyle(WidgetSystemColor.text4)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Spacer(minLength: 0)
                Text("相机扫码，或点开 App 生成可打印卡片")
                    .font(.system(size: 7.5))
                    .foregroundStyle(WidgetSystemColor.text4)
                    .lineLimit(1)
            }
        }
        .padding(2)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                WidgetSectionLabel(text: "LAUNCH / 固定流程")
                Spacer(minLength: 0)
                Text("QR")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.accent)
            }
            HStack(spacing: 10) {
                ForEach([SystemDeepLink.math25, .dictation]) { link in
                    qrTile(link)
                }
            }
            HStack(spacing: 10) {
                ForEach([SystemDeepLink.mistakes, .daily3]) { link in
                    qrTile(link)
                }
            }
        }
        .padding(2)
    }

    private func qrTile(_ link: SystemDeepLink) -> some View {
        Link(destination: link.url) {
            HStack(spacing: 9) {
                WidgetQRImage(link: link, size: 74)
                VStack(alignment: .leading, spacing: 3) {
                    Text(link.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WidgetSystemColor.text1)
                        .lineLimit(1)
                    Text(link.subtitle)
                        .font(.system(size: 7.5))
                        .foregroundStyle(WidgetSystemColor.text4)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}