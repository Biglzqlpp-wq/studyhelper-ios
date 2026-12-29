import SwiftUI

// MARK: - 学习流程 Hub
//
// 十项学习流程功能统一从这里进入；各 Hub 只保留最高频的一两个直达入口。

struct LearningFlowHub: View {
    var body: some View {
        LSPage(no: "LF", en: "LEARNING FLOW",
               title: "学习流程",
               subtitle: "课表空档、书包、碎片、讲解、诊断与知识覆盖。",
               sideTop: "10 项",
               sideBottom: "LOCAL") {

            LSSection(index: "01", title: "时间与准备", trailing: "02")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "calendar.badge.clock", title: "空课表调度",
                                subtitle: "找空档 · 10/20/30 分钟", trailing: "GAP") {
                        TimetableSchedulerPage()
                    }
                    LSEntryTile(icon: "bag", title: "出门自检",
                                subtitle: "课表 / 任务 / 考试自动列", trailing: "TOMORROW") {
                        BackpackPage()
                    }
                }
            }

            LSSection(index: "02", title: "碎片与表达", trailing: "03")
            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "square.stack.3d.up", title: "碎片队列",
                                subtitle: "1 / 3 / 5 分钟一小口", trailing: "QUEUE") {
                        FragmentQueuePage()
                    }
                    LSEntryTile(icon: "waveform", title: "英语口语日记",
                                subtitle: "30 秒录音 · 转写 · 重录", trailing: "EN") {
                        SpokenDiaryPage()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "camera.macro", title: "学科观察日志",
                                subtitle: "拍照带日期 / 科目 / 章节", trailing: "LOG") {
                        ObservationLogPage()
                    }
                    Rectangle()
                        .fill(.clear)
                        .frame(maxWidth: .infinity)
                }
            }

            LSSection(index: "03", title: "讲解与诊断", trailing: "02")
            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "person.wave.2", title: "三分钟小老师",
                                subtitle: "抽考点 · 录音 · 三项自评", trailing: "TEACH") {
                        MiniTeacherPage()
                    }
                    LSEntryTile(icon: "chart.xyaxis.line", title: "考试策略诊断",
                                subtitle: "逐题用时 · 跳过 · 改答案", trailing: "POST") {
                        ExamStrategyPage()
                    }
                }
            }

            LSSection(index: "04", title: "知识与工具", trailing: "03")
            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "function", title: "公式卡",
                                subtitle: "物理化学 · 数值与单位校验", trailing: "SI") {
                        FormulaCardPage()
                    }
                    LSEntryTile(icon: "text.book.closed", title: "古诗文遮句",
                                subtitle: "遮句 · 首字提示 · 语音检查", trailing: "VERSE") {
                        VerseGapPage()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "square.grid.3x3", title: "知识覆盖率",
                                subtitle: "学过 / 练过 / 掌握热力图", trailing: "GRID") {
                        CoverageHeatmapPage()
                    }
                    Rectangle()
                        .fill(.clear)
                        .frame(maxWidth: .infinity)
                }
            }

            DSCard {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSTag(text: "LOCAL FIRST", tone: .ghost)
                    Text("录音、图片与公式计算都在本机完成；知识覆盖与考点抽题读已有的知识网格缓存，不新增服务端接口。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }
        }
    }
}