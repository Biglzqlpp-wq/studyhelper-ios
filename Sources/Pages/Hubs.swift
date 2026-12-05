import SwiftUI

// MARK: - 学习 Tab

struct LearningHub: View {
    @State private var showAllTools = false

    var body: some View {
        LSPage(no: "02", en: "STUDY", title: "学习",
               subtitle: "任务、计时、计划与每日回顾。",
               sideTop: "4 + 14", sideBottom: "LOCAL", back: false) {

            LSSection(index: "01", title: "常用", trailing: "04")

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "character.book.closed", title: "每日学习",
                                subtitle: "单词 · 背诵 · 范文", trailing: "DAILY") {
                        VocabPage()
                    }
                    LSEntryTile(icon: "arrow.triangle.2.circlepath", title: "考点复习",
                                subtitle: "三档自测 · 遗忘曲线", trailing: "SM-2") {
                        ReviewPage()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "timer", title: "计时器",
                                subtitle: "一个任务一段专注", trailing: "RUN") {
                        TimerPage()
                    }
                    LSEntryTile(icon: "calendar", title: "日历",
                                subtitle: "任务与专注叠层", trailing: "MONTH") {
                        CalendarPage()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "arrow.triangle.branch", title: "学习流程",
                                subtitle: "空档 · 书包 · 碎片 · 口语 · 观察 · 讲解 · 诊断 · 公式 · 古诗 · 覆盖",
                                trailing: "10") {
                        LearningFlowHub()
                    }
                    LSEntryTile(icon: "square.stack.3d.up.fill", title: "碎片复习",
                                subtitle: "听写 · 快闪 · 离线音频 · 周末看板", trailing: "FR") {
                        FragmentReviewHub()
                    }
                }
            }

            LSSection(index: "02", title: "全部工具", trailing: "MORE")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    if showAllTools {
                        LSCardGroupLabel(text: "输入与资料")
                        LSNavRow(icon: "doc.text.viewfinder", title: "识图导入", subtitle: "原版直传 / 本机 OCR，四个去向", trailing: "OCR") {
                            OCRImportPage()
                        }
                        LSNavRow(icon: "pencil.tip.crop.circle", title: "手写批注", subtitle: "Apple Pencil 圈画 · 分层笔迹 · 导出 PDF", trailing: "INK") {
                            InkLibraryPage()
                        }
                        LSNavRow(icon: "printer", title: "打印与导出", subtitle: "错题册 / 公式 / 背诵稿 / 周任务表", trailing: "PDF") {
                            PrintCenterPage()
                        }
                        LSNavRow(icon: "doc.viewfinder", title: "扫描", subtitle: "连拍多页、找边校正，导出 PDF", trailing: "SCAN") {
                            ScanPage()
                        }
                        LSNavRow(icon: "note.text", title: "笔记", subtitle: "原件与识别文本分开存，可补 OCR", trailing: "LOCAL") {
                            PrivacyGate { NotesPage() }
                        }
                        LSNavRow(icon: "mic", title: "语音速记", subtitle: "说一句转文字，进收集箱再分类", trailing: "VOICE") {
                            VoiceNotePage()
                        }
                        LSNavRow(icon: "tray", title: "收集箱", subtitle: "速记 → 笔记 / 错题 / 计划", trailing: "INBOX") {
                            InboxPage()
                        }
                        LSNavRow(icon: "externaldrive.connected.to.line.below", title: "云盘", subtitle: "上传资料，在线阅读与链接分享", trailing: "CLOUD") {
                            DrivePage()
                        }
                        LSNavRow(icon: "doc.richtext", title: "学习文档", subtitle: "AI 讲义 · PDF / Word 预览", trailing: "DOCS") {
                            DocsPage()
                        }

                        LSCardGroupLabel(text: "记录与提醒")
                        LSNavRow(icon: "lock.shield", title: "专注锁", subtitle: "专注计时 + 灵动岛倒计时", trailing: "FOCUS") {
                            FocusView()
                        }
                        LSNavRow(icon: "bell.badge", title: "提醒中心", subtitle: "多次通知、免打扰与排程预览", trailing: "60") {
                            ReminderCenterPage()
                        }
                        LSNavRow(icon: "calendar", title: "计划", subtitle: "按日期管理任务", trailing: "PLAN") {
                            PlanPage()
                        }
                        LSNavRow(icon: "list.bullet.clipboard", title: "每日问卷", subtitle: "每天一分钟回顾", trailing: "1 MIN") {
                            PrivacyGate { SurveyPage() }
                        }

                        LSCardGroupLabel(text: "拓展")
                        LSNavRow(icon: "chart.bar.doc.horizontal", title: "成绩档案", subtitle: "填分数 / 卷子图片 · 生成攻略", trailing: "7 SUBJ") {
                            PlacementPage()
                        }
                        LSNavRow(icon: "globe.asia.australia", title: "地理地图", subtitle: "3D 地球 · 六图层 · 区域详情", trailing: "3D") {
                            GeoMapPage()
                        }
                        LSNavRow(icon: "switch.2", title: "系统集成", subtitle: "StandBy · 锁屏卡 · 控制中心 · Siri", trailing: "SYS") {
                            SystemIntegrationPage()
                        }
                    }

                    LSExpandRow(title: "全部工具",
                                count: showAllTools ? nil : 16,
                                expanded: showAllTools) {
                        withAnimation(.easeOut(duration: 0.18)) { showAllTools.toggle() }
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
    @State private var showAllTools = false

    var body: some View {
        LSPage(no: "03", en: "PRACTICE", title: "练习",
               subtitle: "组卷、错题、作文、精听、讲评与冲刺。",
               sideTop: "6 MODULES", sideBottom: "DRILL", back: false) {

            LSSection(index: "01", title: "常用", trailing: "02")

            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                LSEntryTile(icon: "doc.text.magnifyingglass", title: "试卷工坊",
                            subtitle: "组卷、答题与判分", trailing: "EXAM") {
                    ExamWorkshopPage()
                }
                LSEntryTile(icon: "exclamationmark.bubble", title: "错题本",
                            subtitle: "筛选、重做与标签", trailing: "12") {
                    MistakeBookPage()
                }
            }

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "person.wave.2", title: "三分钟小老师",
                             subtitle: "随机抽考点，录音讲解并三项自评", trailing: "TEACH") {
                        MiniTeacherPage()
                    }
                    LSNavRow(icon: "chart.xyaxis.line", title: "考试策略诊断",
                             subtitle: "逐题用时 · 跳过 · 改答案 · 考后建议", trailing: "POST") {
                        ExamStrategyPage()
                    }
                }
            }

            LSSection(index: "02", title: "更多练习", trailing: "MORE")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    if showAllTools {
                        LSNavRow(icon: "character.book.closed", title: "英语默写",
                                 subtitle: "词表、听写与统计", trailing: "U5") {
                            DictationPage()
                        }
                        LSNavRow(icon: "headphones", title: "英语精听",
                                 subtitle: "逐句播放 · 点词入库 · 跟读", trailing: "10 MIN") {
                            ListeningPage()
                        }
                        LSNavRow(icon: "wifi.slash", title: "考前离线包",
                                 subtitle: "整卷 / 科目 / 单元 · 断网作答 · 联网补报", trailing: "OFFLINE") {
                            OfflineExamPackPage()
                        }
                        LSNavRow(icon: "chart.bar.doc.horizontal", title: "错因周报",
                                 subtitle: "五类错因 Top3 · 变式二刷", trailing: "WEEK") {
                            MistakeWeeklyPage()
                        }
                        LSNavRow(icon: "pencil.and.outline", title: "作文批改",
                                 subtitle: "语文 / 英语 · 逐句问题 · 升格示例", trailing: "CN EN") {
                            EssayPage()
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

                    LSExpandRow(title: "更多练习",
                                count: showAllTools ? nil : 9,
                                expanded: showAllTools) {
                        withAnimation(.easeOut(duration: 0.18)) { showAllTools.toggle() }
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

            VStack(spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "books.vertical", title: "六科提高",
                                subtitle: "六科独立交互页", trailing: "WK") {
                        BoostPage()
                    }
                    LSEntryTile(icon: "point.3.connected.trianglepath.dotted", title: "知识网格",
                                subtitle: "科目 → 单元 → 考点", trailing: "NATIVE") {
                        KnowledgeGridPage()
                    }
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    LSEntryTile(icon: "bubble.left.and.bubble.right", title: "问 AI",
                                subtitle: "提问与历史记录", trailing: "AI") {
                        AskAIPage()
                    }
                    LSEntryTile(icon: "wand.and.stars", title: "对接 AI",
                                subtitle: "配置与任务结果", trailing: "QUEUE") {
                        BriefAIPage()
                    }
                }
            }

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSNavRow(icon: "square.grid.3x3", title: "知识覆盖率热力图",
                             subtitle: "学过 / 练过 / 掌握，突出未覆盖章节", trailing: "GRID") {
                        CoverageHeatmapPage()
                    }
                    LSNavRow(icon: "function", title: "公式卡与单位校验",
                             subtitle: "物理化学公式，本地数值计算", trailing: "SI") {
                        FormulaCardPage()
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

            LSSection(index: "01", title: "数据与设置", trailing: "04")

            DSCard(padding: 12) {
                VStack(spacing: 0) {
                    LSRouteRow(title: "Today OS 2.1 全量中枢", subtitle: "状态/决策审计/多科校次/手表协同/数据体检/14天自评",
                               value: "离线可用", icon: "cpu") {
                        TodayOSFullCenterView()
                    }
                    LSRouteRow(title: "本地版本", subtitle: "每日自动快照 · 误删或考前回退",
                               value: "自动", icon: "clock.arrow.circlepath") {
                        BackupPage()
                    }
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
                    LSRouteRow(title: "系统集成", subtitle: "StandBy、锁屏卡、控制中心、Siri 与隐私锁",
                               value: "SYS", icon: "switch.2") {
                        SystemIntegrationPage()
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
            // 未设置头像时显示姓名首字，点按可进相册更换。
            AvatarButton(size: 54)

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
