import SwiftUI

// MARK: - #14 理化生「一字之差」高频判断陷阱 1 分钟 10 题快刷 + 自建坑位（100% 端侧离线）

struct TrapJudgeItem: Codable, Identifiable, Equatable {
    let id: String
    let subject: String
    let statement: String
    let isTrue: Bool
    let trapWord: String
    let counterExample: String
}

struct TrapJudgeFlashPage: View {
    static let builtinBank: [TrapJudgeItem] = [
        .init(id: "c1", subject: "化学", statement: "标准状况下，22.4 L 水中含有的分子数为 NA", isTrue: false, trapWord: "标准状况下的水", counterExample: "标况（0℃）下水是液态，不能用 22.4 L/mol 计算！"),
        .init(id: "c2", subject: "化学", statement: "1 mol Fe 与足量稀硝酸反应，转移电子数为 3 NA", isTrue: true, trapWord: "足量稀硝酸", counterExample: "硝酸过量将铁氧化为 +3 价 Fe³⁺；若铁过量则生成 Fe²⁺ 转移 2 NA。"),
        .init(id: "c3", subject: "化学", statement: "向恒温恒容密闭容器中充入惰性气体，压强增大，平衡向气体体积减小方向移动", isTrue: false, trapWord: "恒容充惰性气体", counterExample: "恒容充惰气各反应物浓度不变，反应速率与平衡均不移动！"),
        .init(id: "c4", subject: "化学", statement: "pH = 1 的硫酸溶液中，c(H⁺) = 0.1 mol/L", isTrue: true, trapWord: "已知 pH 求 c(H⁺)", counterExample: "无论几元酸，pH 直接决定 c(H⁺) = 10^(-pH)，别再乘以 2！"),
        .init(id: "c5", subject: "化学", statement: "Na₂O₂ 中阴阳离子个数比为 1:1", isTrue: false, trapWord: "阴阳离子比", counterExample: "Na₂O₂ 由 2 个 Na⁺ 和 1 个 O₂²⁻（过氧根整体）构成，阴阳离子比为 1:2！"),
        .init(id: "b1", subject: "生物", statement: "所有酶的化学本质都是蛋白质，都在核糖体上合成", isTrue: false, trapWord: "所有酶", counterExample: "绝大多数酶是蛋白质，极少数酶是 RNA（在细胞核等处转录合成）！"),
        .init(id: "b2", subject: "生物", statement: "没有叶绿体的细胞一定不能进行光合作用", isTrue: false, trapWord: "没有叶绿体", counterExample: "蓝细菌（原核生物）无叶绿体，但含叶绿素和藻蓝素，能进行光合作用！"),
        .init(id: "b3", subject: "生物", statement: "人体成熟红细胞吸收葡萄糖的方式是协助扩散，不消耗 ATP", isTrue: true, trapWord: "成熟红细胞吸糖", counterExample: "小肠绒毛上皮细胞吸收葡萄糖是主动运输，但哺乳动物红细胞是协助扩散！"),
        .init(id: "b4", subject: "生物", statement: "兴奋在神经元之间的传递是双向的", isTrue: false, trapWord: "神经元之间", counterExample: "神经纤维上可双向传导；神经元之间（突触）只能单向传递（递质只能由突触前膜释放）！"),
        .init(id: "b5", subject: "生物", statement: "基因突变一定会导致生物性状的改变", isTrue: false, trapWord: "一定导致性状改变", counterExample: "由于密码子的简并性、隐性纯合变杂合等原因，基因突变不一定改变性状。"),
        .init(id: "p1", subject: "物理", statement: "静摩擦力方向总是与物体运动方向相反，且一定不做功", isTrue: false, trapWord: "静摩擦力一定不做功", counterExample: "传送带加速带动物块时，静摩擦力方向与运动方向相同，做正功！"),
        .init(id: "p2", subject: "物理", statement: "滑动摩擦力总是阻碍物体的相对运动，但不一定阻碍物体的运动", isTrue: true, trapWord: "相对运动", counterExample: "把静止木块轻放运动传送带上，滑动摩擦力是动力、做正功。"),
        .init(id: "p3", subject: "物理", statement: "物体所受合外力越大，其加速度越大，速度也一定越大", isTrue: false, trapWord: "速度一定越大", counterExample: "合外力决定加速度，不决定速度大小（如竖直上抛最高点 a=g 但 v=0）。"),
        .init(id: "p4", subject: "物理", statement: "带电粒子垂直进入匀强磁场做匀速圆周运动，其周期与速率无关", isTrue: true, trapWord: "周期与速率无关", counterExample: "T = 2πm/(qB) 确实与速度 v 无关，但轨道半径 R = mv/(qB) 与 v 成正比。"),
        .init(id: "p5", subject: "物理", statement: "感应电流产生的磁场方向总是与原磁场方向相反", isTrue: false, trapWord: "总是相反", counterExample: "楞次定律是「增反减同」：原磁通量减小时，感应磁场与原磁场同向！")
    ]

    private let customKey = "todayos.trapjudge.custom.v1"

    @State private var subjectFilter: String = "全部"
    @State private var customItems: [TrapJudgeItem] = []
    @State private var index: Int = 0
    @State private var answeredCorrect: Bool? = nil
    @State private var scoreCorrect = 0
    @State private var scoreTotal = 0
    @State private var showAddSheet = false

    // 新增自建坑位字段
    @State private var newSub = "化学"
    @State private var newStmt = ""
    @State private var newIsTrue = false
    @State private var newTrap = ""
    @State private var newReason = ""

    private var activeList: [TrapJudgeItem] {
        let all = customItems + Self.builtinBank
        if subjectFilter == "全部" { return all }
        return all.filter { $0.subject == subjectFilter }
    }

    private var current: TrapJudgeItem? {
        guard !activeList.isEmpty else { return nil }
        return activeList[index % activeList.count]
    }

    var body: some View {
        LSPage(no: "TRAP", en: "TRUE OR FALSE", title: "理化生一字之差快刷",
               subtitle: "专杀基础选择题里的文字陷阱，5 秒一题，答错立刻标红关键字与经典反例。",
               sideTop: scoreTotal > 0 ? "\(scoreCorrect)/\(scoreTotal)" : "READY", sideBottom: subjectFilter, back: true) {

            HStack(spacing: DS.Spacing.tight) {
                ForEach(["全部", "物理", "化学", "生物"], id: \.self) { sub in
                    Button(sub) {
                        DSHaptics.tap()
                        subjectFilter = sub
                        index = 0
                        answeredCorrect = nil
                    }
                    .font(DS.Typography.caption.weight(subjectFilter == sub ? .bold : .medium))
                    .foregroundStyle(subjectFilter == sub ? Color.black : DS.Palette.text2)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(subjectFilter == sub ? DS.Palette.brass : DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }

            if let item = current {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        HStack {
                            Text(item.subject)
                                .font(DS.Typography.tag)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, DS.Spacing.sm)
                                .padding(.vertical, DS.Spacing.xxs)
                                .background(DS.Palette.subject(item.subject))
                            Spacer()
                            Text("第 \((index % activeList.count) + 1) / \(activeList.count) 题")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }

                        Text(item.statement)
                            .font(DS.Typography.reading.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineSpacing(6)
                            .padding(.vertical, DS.Spacing.tight)

                        if answeredCorrect == nil {
                            HStack(spacing: DS.Spacing.control) {
                                Button {
                                    submit(choice: false, item: item)
                                } label: {
                                    Label("这句话是错的 ❌", systemImage: "xmark.circle.fill")
                                        .font(DS.Typography.bodyStrong)
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                }
                                .buttonStyle(LSButtonStyle(kind: .ghost))

                                Button {
                                    submit(choice: true, item: item)
                                } label: {
                                    Label("这句话是对的 ✅", systemImage: "checkmark.circle.fill")
                                        .font(DS.Typography.bodyStrong)
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                }
                                .buttonStyle(LSButtonStyle(kind: .primary))
                            }
                        } else {
                            let ok = answeredCorrect == true
                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                Text(ok ? "判断正确！（该说法为「\(item.isTrue ? "正确" : "错误")」）" : "踩坑了！正确判断应为「\(item.isTrue ? "正确" : "错误")」")
                                    .font(DS.Typography.cardTitle)
                                    .foregroundStyle(ok ? DS.Palette.success : DS.Palette.danger)

                                Text("关键字眼：\(item.trapWord)")
                                    .font(DS.Typography.caption.weight(.bold))
                                    .foregroundStyle(DS.Palette.warning)

                                Text(item.counterExample)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineSpacing(4)
                            }
                            .padding(DS.Spacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ok ? DS.Palette.success.opacity(0.10) : DS.Palette.accentSoft)
                            .overlay(Rectangle().stroke(ok ? DS.Palette.success.opacity(0.5) : DS.Palette.danger.opacity(0.6), lineWidth: 1))

                            Button("下一题 ›") {
                                DSHaptics.tap()
                                index += 1
                                answeredCorrect = nil
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                }
            }

            Button {
                DSHaptics.tap()
                showAddSheet = true
            } label: {
                Label("把我今天刚踩过的坑加进题库", systemImage: "plus.circle")
                    .font(DS.Typography.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
        .onAppear { loadCustom() }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack {
                Form {
                    Picker("科目", selection: $newSub) {
                        ForEach(["物理", "化学", "生物"], id: \.self) { Text($0).tag($0) }
                    }
                    TextField("易错说法（如：标况下 22.4L 苯含 NA 分子）", text: $newStmt)
                    Toggle("该说法本身是对的", isOn: $newIsTrue)
                    TextField("陷阱关键字（如：标况下苯）", text: $newTrap)
                    TextField("反例解释（如：标况下苯是固体）", text: $newReason)
                }
                .navigationTitle("新增一条陷阱判断")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("取消") { showAddSheet = false } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("保存") {
                            let item = TrapJudgeItem(
                                id: UUID().uuidString.lowercased(),
                                subject: newSub,
                                statement: newStmt.trimmingCharacters(in: .whitespacesAndNewlines),
                                isTrue: newIsTrue,
                                trapWord: newTrap.isEmpty ? "关键词" : newTrap,
                                counterExample: newReason.isEmpty ? "请结合课本定义核对。" : newReason
                            )
                            guard !item.statement.isEmpty else { return }
                            customItems.insert(item, at: 0)
                            saveCustom()
                            newStmt = ""; newTrap = ""; newReason = ""
                            showAddSheet = false
                            GlobalToastCenter.shared.show("已加入个人陷阱快刷库")
                        }
                    }
                }
            }
            .studyToneColorScheme()
        }
    }

    private func submit(choice: Bool, item: TrapJudgeItem) {
        let ok = (choice == item.isTrue)
        answeredCorrect = ok
        scoreTotal += 1
        if ok {
            scoreCorrect += 1
            DSHaptics.success()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        if let ev = LearningEventV1.answer(
            questionId: "trap-\(item.id)",
            subject: item.subject,
            knowledgeIds: [item.trapWord],
            evidence: ok ? .independentCorrect : .independentIncorrect,
            result: ok ? "correct" : "incorrect"
        ) {
            LearningEventStore.shared.record(ev)
        }
    }

    private func loadCustom() {
        if let d = UserDefaults.standard.data(forKey: customKey),
           let list = try? JSONDecoder().decode([TrapJudgeItem].self, from: d) {
            customItems = list
        }
    }

    private func saveCustom() {
        if let d = try? JSONEncoder().encode(customItems) {
            UserDefaults.standard.set(d, forKey: customKey)
        }
    }
}
