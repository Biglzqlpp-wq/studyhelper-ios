import SwiftUI

// MARK: - 碎片复习 Hub
//
// 四块轻量能力共用同一套本机存档与朗读通路，入口收在一个二级页里：
// 听写背诵 / 错题思路快闪 / 随身离线音频 / 周末学习看板。

struct FragmentReviewHub: View {
    var body: some View {
        LSPage(no: "FR", en: "FRAGMENT REVIEW",
               title: "碎片复习",
               subtitle: "睡前、坐车、课间的十分钟，也能推进一点。",
               sideTop: "04 块",
               sideBottom: "LOCAL") {

            LSSection(index: "01", title: "十分钟以内", trailing: "02")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "ear.badge.waveform", title: "听写与背诵",
                                subtitle: "中文想英文 · 挖空 · 朗读", trailing: "DRILL") {
                        FragmentDictationPage()
                    }
                    LSEntryTile(icon: "bolt.badge.clock", title: "错题思路快闪",
                                subtitle: "只看题干 · 卡壳回流电脑", trailing: "FLASH") {
                        MistakeFlashPage()
                    }
                }
            }

            LSSection(index: "02", title: "随身与周末", trailing: "02")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "headphones", title: "随身离线音频",
                                subtitle: "听力 / 拼读 / 文言 / 复述", trailing: "AUDIO") {
                        OfflineAudioLibraryPage()
                    }
                    LSEntryTile(icon: "calendar.badge.checkmark", title: "周末学习看板",
                                subtitle: "待打印卷子 · 薄弱专题", trailing: "WEEKEND") {
                        WeekendBoardPage()
                    }
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("怎么用")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("四块能力都只读写本机主存档：单词与古诗文来自已有词库 / 篇库，错题来自错题本，音频复用服务端 TTS 缓存与随包语音包。联网时自动补缓存，断网仍可用。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
    }
}

/// 碎片复习的统一日期口径，避免四个页面各写一套。
enum FragmentDay {
    static func key(_ date: Date = Date()) -> String {
        VocabDate.key(date)
    }

    static func offset(_ days: Int, from date: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    /// 本周周六（周一为 1，周日为 7）。
    static func weekendStart(_ date: Date = Date()) -> Date {
        let weekday = Calendar.current.component(.weekday, from: date) // 周日 = 1
        let mondayIndex = ((weekday + 5) % 7) + 1
        return offset(6 - mondayIndex, from: Calendar.current.startOfDay(for: date))
    }

    /// 下一个周末的周六；如果本周六已经过去，就顺延到下周。
    static func upcomingWeekendStart(_ date: Date = Date()) -> Date {
        let start = weekendStart(date)
        if start < Calendar.current.startOfDay(for: date) {
            return offset(7, from: start)
        }
        return start
    }

    static func isWeekend(_ date: Date = Date()) -> Bool {
        let weekday = Calendar.current.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }
}