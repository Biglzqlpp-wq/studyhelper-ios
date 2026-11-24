import SwiftUI

// MARK: - 学习 Tab

struct LearningHub: View {
    var body: some View {
        LSPage(no: "02", en: "STUDY", title: "学习",
               subtitle: "任务、计时、计划与每日回顾。",
               sideTop: "4 MODULES", sideBottom: "LOCAL", back: false) {

            LSSection(index: "01", title: "学习工具", trailing: "14")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "calendar", title: "日历", subtitle: "任务、专注与学习记录叠加", trailing: "MONTH") {
                        CalendarPage()
                    }
                    LSNavRow(icon: "character.book.closed", title: "英语词汇", subtitle: "每日新词 + 复习曲线", trailing: "DAILY") {
                        VocabPage()
                    }
                    LSNavRow(icon: "timer", title: "计时器", subtitle: "记录每个任务的用时", trailing: "RUN") {
                        TimerPage()
                    }
                    LSNavRow(icon: "lock.shield", title: "专注锁", subtitle: "专注计时 + 灵动岛倒计时", trailing: "FOCUS") {
                        FocusView()
                    }
                    LSNavRow(icon: "bell.badge", title: "提醒中心", subtitle: "多次通知、免打扰与排程预览", trailing: "60") {
                        ReminderCenterPage()
                    }
                    LSNavRow(icon: "doc.text.viewfinder", title: "识图导入", subtitle: "原版直传 / 本机 OCR，四个去向", trailing: "OCR") {
                        OCRImportPage()
                    }
                    LSNavRow(icon: "note.text", title: "笔记", subtitle: "原件与识别文本分开存，可补 OCR", trailing: "LOCAL") {
                        NotesPage()
                    }
                    LSNavRow(icon: "doc.viewfinder", title: "扫描", subtitle: "连拍多页、找边校正，导出 PDF", trailing: "SCAN") {
                        ScanPage()
                    }
                    LSNavRow(icon: "externaldrive.connected.to.line.below", title: "云盘", subtitle: "上传资料，在线阅读与链接分享", trailing: "CLOUD") {
                        DrivePage()
                    }
                    LSNavRow(icon: "globe.asia.australia", title: "地理地图", subtitle: "3D 地球 · 六图层 · 区域详情", trailing: "3D") {
                        GeoMapPage()
                    }
                    LSNavRow(icon: "calendar", title: "计划", subtitle: "按日期管理任务", trailing: "PLAN") {
                        PlanPage()
                    }
                    LSNavRow(icon: "list.bullet.clipboard", title: "每日问卷", subtitle: "每天一分钟回顾", trailing: "1 MIN") {
                        SurveyPage()
                    }
                    LSNavRow(icon: "arrow.triangle.2.circlepath", title: "考点复习", subtitle: "三档自测 · 遗忘曲线 · 每日检测", trailing: "SM-2") {
                        ReviewPage()
                    }
                    LSNavRow(icon: "chart.bar.doc.horizontal", title: "成绩档案", subtitle: "填分数 / 卷子图片 · 生成攻略", trailing: "7 SUBJ") {
                        PlacementPage()
                    }
                }
            }

            DSCard {
                HStack(spacing: 9) {
                    LSTag(text: "LINK")
                    Text("计时与计划共用 Windows 端的 taskId / timer 语义，同步后不会重复计时。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }
        }
    }
}

// MARK: - 练习 Tab

struct PracticeHub: View {
    var body: some View {
        LSPage(no: "03", en: "PRACTICE", title: "练习",
               subtitle: "组卷、错题、默写、讲评与冲刺。",
               sideTop: "5 MODULES", sideBottom: "DRILL", back: false) {

            LSSection(index: "01", title: "练习工具", trailing: "05")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "doc.text.magnifyingglass", title: "试卷工坊",
                             subtitle: "组卷、答题、判分与历史", trailing: "12 题") {
                        ExamWorkshopPage()
                    }
                    LSNavRow(icon: "exclamationmark.bubble", title: "错题本",
                             subtitle: "筛选、重做、标签", trailing: "12") {
                        MistakeBookPage()
                    }
                    LSNavRow(icon: "character.book.closed", title: "英语默写",
                             subtitle: "词表、听写与统计", trailing: "U5") {
                        DictationPage()
                    }
                    LSNavRow(icon: "text.book.closed", title: "单元讲评",
                             subtitle: "单元选择与讲评标记", trailing: "9.2") {
                        UnitReviewPage()
                    }
                    LSNavRow(icon: "flag.checkered", title: "考试冲刺",
                             subtitle: "范围速览、循环补弱与收尾小结", trailing: "SPRINT") {
                        SprintPage()
                    }
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: 7) {
                    Text("WORKFLOW / 练习顺序")
                        .font(DS.Typography.label)
                        .tracking(1.6)
                        .foregroundStyle(DS.Palette.text4)
                    Text("先组卷作答，再进错题本按错因重做，最后用单元讲评收口。整条链路共用同一份本地存档。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
    }
}

// MARK: - 提高 Tab

struct BoostHub: View {
    var body: some View {
        LSPage(no: "04", en: "BOOST", title: "提高",
               subtitle: "六科突破、知识网格与 AI 协作。",
               sideTop: "4 MODULES", sideBottom: "BOOST", back: false) {

            LSSection(index: "01", title: "提高工具", trailing: "04")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "books.vertical", title: "六科提高",
                             subtitle: "六科独立交互页（内嵌 HTML）", trailing: "WK") {
                        BoostPage()
                    }
                    LSNavRow(icon: "point.3.connected.trianglepath.dotted", title: "知识网格",
                             subtitle: "科目 → 单元 → 考点，原生树与详情", trailing: "NATIVE") {
                        KnowledgeGridPage()
                    }
                    LSNavRow(icon: "bubble.left.and.bubble.right", title: "问 AI",
                             subtitle: "提问与历史记录", trailing: "AI") {
                        AskAIPage()
                    }
                    LSNavRow(icon: "wand.and.stars", title: "对接 AI",
                             subtitle: "配置与任务结果", trailing: "QUEUE") {
                        BriefAIPage()
                    }
                }
            }

            DSCard {
                HStack(alignment: .top, spacing: 9) {
                    LSTag(text: "原生", tone: .cold)
                    Text("知识网格已改为纯原生 SwiftUI（科目 / 单元折叠、考点详情、BV 绑定与本机计时）；六科提高仍是 WKWebView 局部内嵌。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            }
        }
    }
}

// MARK: - 我的 Tab

struct MePage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        LSPage(no: "13", en: "ME", title: "我的",
               subtitle: "身份、同步与这台设备的状态。",
               sideTop: "ACCESS", sideBottom: "LEVEL 02", back: false) {

            identityCard

            DSCard {
                VStack(alignment: .leading, spacing: 8) {
                    LSCardHeader(kicker: "SYNC / 同步", tag: sync.channelText.uppercased())
                    kv("通道", sync.channelText)
                    kv("本地版本", "rev \(store.rev)")
                    kv("待同步", store.isDirty ? "有改动" : "无",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success, last: true)
                    Button {
                        Task { await sync.syncNow(reason: "me") }
                    } label: {
                        Text("立即同步 SYNC NOW").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    .padding(.top, 4)
                }
            }

            LSSection(index: "01", title: "数据与设置", trailing: "03")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSRouteRow(title: "数据", subtitle: "专注时长与六科分布",
                               value: "本周", icon: "chart.bar.xaxis") {
                        DataPage()
                    }
                    LSRouteRow(title: "健康", subtitle: "HealthKit 睡眠导入",
                               value: "已授权", icon: "heart.text.square") {
                        HealthView()
                    }
                    LSRouteRow(title: "设置", subtitle: "服务端地址与同步策略",
                               value: "v\(appVersion)", icon: "gearshape") {
                        SettingsPage()
                    }
                }
            }

            LSSection(index: "02", title: "关于", trailing: "ABOUT")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("形态", "纯原生 SwiftUI · 15 页")
                    kv("签名", "免费自签 · 7 天", tint: DS.Palette.warning)
                    kv("版本", "StudyHelper \(appVersion)", last: true)
                    Text("到期前需在爱思助手重新签名并覆盖安装，本地存档不会丢失。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 9)
                }
            }
        }
    }

    private var identityCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Rectangle()
                    .fill(LinearGradient(colors: [DS.Palette.accentSoft, .clear],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(initials)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text1)
            }
            .frame(width: 54, height: 54)
            .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
            .overlay(alignment: .bottomTrailing) {
                Rectangle()
                    .fill(DS.Palette.brass)
                    .frame(width: 1, height: 9)
                    .offset(x: -1, y: -1)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(auth.accountName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1)
                Text(auth.isSignedIn ? "PRTS AUTHORIZED · 已登录" : "PRTS AUTHORIZED · 匿名存档")
                    .font(DS.Typography.label)
                    .tracking(1.4)
                    .foregroundStyle(DS.Palette.text4)
                HStack(spacing: 5) {
                    Chip(text: sync.channelText, tint: DS.Palette.success)
                    Chip(text: "rev \(store.rev)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var initials: String {
        let trimmed = auth.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "FZ" : String(trimmed.prefix(2)).uppercased()
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    private func kv(_ key: String, _ value: String,
                    tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            Spacer()
            Text(value)
                .font(DS.Typography.label)
                .foregroundStyle(tint)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }
}
