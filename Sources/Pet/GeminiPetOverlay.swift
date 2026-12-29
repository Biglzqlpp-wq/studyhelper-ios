import SwiftUI

private struct PetSparkParticle: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    let dx: CGFloat
    let dy: CGFloat
    let rot: Double
}

/// 全局无损高清悬浮星轨大猫 / 猫娘（柔顺局部摇曳不乱上下伸缩 + 交叉淡入淡出连贯动作 + 自主生活行为树 + 星光粒子）。
struct GeminiPetOverlay: View {
    @ObservedObject private var pet = GeminiPetStore.shared
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore

    @State private var posX: CGFloat = 0
    @State private var posY: CGFloat = 0
    @State private var positioned = false
    @State private var dragDelta: CGSize = .zero
    @State private var dragTilt: Double = 0
    @State private var isDragging = false

    @State private var scaleX: CGFloat = 1.0
    @State private var scaleY: CGFloat = 1.0
    @State private var jumpY: CGFloat = 0
    @State private var sway = false
    @State private var sparks: [PetSparkParticle] = []
    @State private var sparkExpanded = false

    var body: some View {
        GeometryReader { geo in
            if pet.visible {
                Group {
                    if pet.collapsed {
                        collapsedPill
                            .position(x: geo.size.width - 58, y: max(120, geo.size.height - 126))
                    } else {
                        floatingPetView
                            .opacity(pet.isFocusSilenced ? 0.30 : 1.0)
                            .allowsHitTesting(!pet.isFocusSilenced)
                            .position(
                                x: clampedX(posX + dragDelta.width, in: geo.size),
                                y: clampedY(posY + dragDelta.height, in: geo.size)
                            )
                            .gesture(
                                DragGesture(minimumDistance: 6)
                                    .onChanged { v in
                                        if !isDragging {
                                            isDragging = true
                                            withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                                                scaleX = 0.94
                                                scaleY = 1.07
                                            }
                                        }
                                        let vx = v.translation.width - dragDelta.width
                                        dragDelta = v.translation
                                        let nextTilt = max(-18, min(18, Double(-vx) * 1.1))
                                        withAnimation(.interpolatingSpring(stiffness: 170, damping: 14)) {
                                            dragTilt = nextTilt
                                        }
                                    }
                                    .onEnded { v in
                                        isDragging = false
                                        let rawX = clampedX(posX + v.translation.width, in: geo.size)
                                        let rawY = clampedY(posY + v.translation.height, in: geo.size)
                                        let snappedX: CGFloat = rawX < geo.size.width / 2 ? 72 : (geo.size.width - 72)
                                        withAnimation(.spring(response: 0.36, dampingFraction: 0.7)) {
                                            posX = snappedX
                                            posY = rawY
                                            dragDelta = .zero
                                            dragTilt = 0
                                        }
                                        runSoftTouch(sx: 1.15, sy: 0.87, jump: false)
                                    }
                            )
                    }
                }
                .onAppear {
                    if !positioned {
                        posX = max(72, geo.size.width - 72)
                        posY = max(140, geo.size.height - 186)
                        positioned = true
                    }
                    // 仅围绕脚底做极柔和微风摇摆（±1.6°），彻底告别纸片上下伸缩！
                    withAnimation(.easeInOut(duration: 2.9).repeatForever(autoreverses: true)) {
                        sway = true
                    }
                    Task { await pet.syncNow(sync: sync, auth: auth, silent: true) }
                }
                .onChange(of: pet.touchEventId) { _ in
                    runSoftTouch(sx: 1.15, sy: 0.87, jump: pet.activity == .pounce)
                    triggerSparks(hearts: pet.burstHearts)
                }
                .onChange(of: pet.morphEventId) { _ in
                    runMorphFlash()
                    triggerSparks(hearts: false)
                }
            }
        }
        .sheet(isPresented: $pet.showSheet) {
            NavigationStack {
                GeminiPetHubPage()
            }
            .environmentObject(sync)
            .environmentObject(auth)
            .studyToneColorScheme()
        }
    }

    private func runSoftTouch(sx: CGFloat, sy: CGFloat, jump: Bool) {
        withAnimation(.interpolatingSpring(stiffness: 300, damping: 13)) {
            scaleX = sx
            scaleY = sy
            if jump { jumpY = -18 }
        }
        Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            withAnimation(.interpolatingSpring(stiffness: 200, damping: 11)) {
                scaleX = 1.0
                scaleY = 1.0
                jumpY = 0
            }
        }
    }

    private func runMorphFlash() {
        withAnimation(.easeIn(duration: 0.14)) {
            scaleX = 0.25
            scaleY = 0.25
        }
        Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            withAnimation(.interpolatingSpring(stiffness: 200, damping: 10)) {
                scaleX = 1.0
                scaleY = 1.0
            }
        }
    }

    private func triggerSparks(hearts: Bool) {
        let syms = hearts ? ["♥", "✦", "♥", "★"] : ["✦", "★", "✧", "✦"]
        let cols: [Color] = hearts
            ? [Color(red: 1.0, green: 0.52, blue: 0.76), DS.Palette.brass, Color(red: 0.76, green: 0.68, blue: 1.0)]
            : [DS.Palette.brass, Color(red: 0.68, green: 0.56, blue: 1.0), Color(red: 0.45, green: 0.86, blue: 1.0)]
        sparkExpanded = false
        sparks = (0..<8).map { i in
            let ang = Double(i) * (.pi * 2.0 / 8.0) + Double.random(in: -0.25...0.25)
            let dist = CGFloat.random(in: 36...68)
            return PetSparkParticle(symbol: syms[i % syms.count], color: cols[i % cols.count], dx: cos(ang) * dist, dy: sin(ang) * dist - 22, rot: Double.random(in: -90...90))
        }
        withAnimation(.easeOut(duration: 0.62)) { sparkExpanded = true }
        Task {
            try? await Task.sleep(nanoseconds: 660_000_000)
            sparks = []
        }
    }

    private func clampedX(_ x: CGFloat, in size: CGSize) -> CGFloat { max(64, min(size.width - 64, x)) }
    private func clampedY(_ y: CGFloat, in size: CGSize) -> CGFloat { max(108, min(size.height - 134, y)) }

    private var floatingPetView: some View {
        let baseScale = pet.currentForm.displayScale
        return VStack(spacing: DS.Spacing.xs) {
            if !pet.bubbleText.isEmpty {
                Text(pet.bubbleText)
                    .font(DS.Typography.micro.weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, DS.Spacing.tight)
                    .frame(maxWidth: 196, alignment: .leading)
                    .background(DS.Palette.card.opacity(0.96))
                    .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1))
                    .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 3) }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            ZStack {
                Ellipse()
                    .fill(Color(red: 0.50, green: 0.42, blue: 0.94).opacity(0.30))
                    .frame(width: 72 * baseScale, height: 10)
                    .offset(y: 56)

                if let img = pet.spriteImage(for: pet.activeSpriteKey) ?? pet.spriteImage(for: "bigcat_sit") {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 128, height: 128)
                        .id(pet.activeSpriteKey)
                        .transition(.opacity)
                        .scaleEffect(x: (pet.flipX ? -1 : 1) * scaleX * baseScale, y: scaleY * baseScale, anchor: .bottom)
                        .rotationEffect(.degrees(dragTilt + pet.actionTiltDeg + (sway ? 1.4 : -1.4)), anchor: .bottom)
                        .offset(y: jumpY)
                }

                ForEach(sparks) { sp in
                    Text(sp.symbol)
                        .font(DS.Typography.caption.weight(.bold))
                        .foregroundStyle(sp.color)
                        .offset(x: sparkExpanded ? sp.dx : 0, y: sparkExpanded ? sp.dy : 0)
                        .rotationEffect(.degrees(sparkExpanded ? sp.rot : 0))
                        .opacity(sparkExpanded ? 0 : 1)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: 132, height: 132)
            .contentShape(Rectangle())
            .onTapGesture { pet.pet(sync: sync, auth: auth) }
            .onLongPressGesture(minimumDuration: 0.35) { DSHaptics.tap(); pet.showSheet = true }

            HStack(spacing: DS.Spacing.xxs) {
                miniActionButton("学习助手", tint: DS.Palette.brass) {
                    DSHaptics.tap()
                    AppFlowCoordinator.shared.activeSheet = .pocketAdvisor
                }
                miniActionButton("变身", tint: DS.Palette.text2) { pet.cycleForm() }
                miniActionButton("喂鱼", tint: DS.Palette.text2) { pet.feed(sync: sync, auth: auth) }
                miniActionButton("收起", tint: DS.Palette.text3) { pet.collapsed = true }
            }
            .padding(DS.Spacing.xxs)
            .background(DS.Palette.card.opacity(0.95))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func miniActionButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(DS.Typography.micro.weight(.semibold)).foregroundStyle(tint).padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
        }
        .buttonStyle(.plain)
    }

    private var collapsedPill: some View {
        HStack(spacing: DS.Spacing.tight) {
            Image(systemName: "location.north.circle.fill")
                .font(DS.Typography.body.weight(.semibold))
                .foregroundStyle(DS.Palette.brass)
            Text("学习助手").font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.text1)
        }
        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
        .background(DS.Palette.card.opacity(0.96))
        .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1))
        .overlay(alignment: .leading) { Rectangle().fill(DS.Palette.brass).frame(width: 3) }
        .contentShape(Rectangle())
        .onTapGesture {
            DSHaptics.tap()
            AppFlowCoordinator.shared.activeSheet = .pocketAdvisor
        }
        .onLongPressGesture(minimumDuration: 0.4) {
            DSHaptics.tap()
            pet.collapsed = false
            pet.say("喵呜~ 我回来陪你学习啦！", seconds: 3.0)
        }
    }
}

/// 星轨猫娘 & 星轨大猫伴学档案页（支持 4 形态无损原画 + 大猫 9 动作模组 + 猫娘生活动作 + 原画微表情）。
struct GeminiPetHubPage: View {
    @ObservedObject private var pet = GeminiPetStore.shared
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @State private var showRenameAlert = false
    @State private var draftName = ""

    private let bigCatActs: [(act: GeminiPetActivity, label: String)] = [
        (.walk, "猫步巡逻"), (.groom, "闭眼洗脸"), (.stretch, "伸大懒腰"),
        (.roll, "翻肚打滚"), (.perch, "伏姿垂尾"), (.hunt, "盯光标扑")
    ]
    private let girlActs: [(act: GeminiPetActivity, label: String)] = [
        (.study, "写星轨笔记"), (.play, "逗小白猫"), (.sit, "坐姿晃腿"),
        (.snack, "吃鲷鱼烧"), (.nap, "抱猫安睡"), (.walk, "漫步巡逻")
    ]
    private let exprItems: [(key: String, label: String)] = [
        ("expr_normal", "普通"), ("expr_wink", "Wink 微笑"),
        ("expr_surprise", "惊讶"), ("expr_playful", "俏皮戳脸")
    ]

    var body: some View {
        LSPage(no: "PET", en: "STARRAIL CATGIRL v3.1 HD", title: pet.state.name,
               subtitle: "无损高清原画 · 60fps 整图平滑 · 连贯动作剧本 · 三端共享进度。",
               sideTop: "LV.\(pet.state.level)", sideBottom: "\(pet.state.fish) FISH", back: true) {
            heroCard
            actionCard
            morphAndModulesCard
            expressionCard
            linesCard
        }
        .task { await pet.syncNow(sync: sync, auth: auth, silent: true) }
        .alert("给星轨猫娘改名", isPresented: $showRenameAlert) {
            TextField("输入专属昵称", text: $draftName)
            Button("取消", role: .cancel) { }
            Button("确定") { pet.rename(draftName, sync: sync, auth: auth) }
        }
    }

    private var heroCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            HStack(spacing: DS.Spacing.md) {
                ZStack {
                    Rectangle().fill(Color(red: 0.08, green: 0.10, blue: 0.15))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    if let img = pet.spriteImage(for: pet.activeSpriteKey) ?? pet.spriteImage(for: "bigcat_sit") {
                        Image(uiImage: img).resizable().scaledToFit().padding(DS.Spacing.tight)
                    }
                }
                .frame(width: 124, height: 136)
                .onTapGesture { pet.pet(sync: sync, auth: auth) }

                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        Text("LV.\(pet.state.level) · \(pet.levelTitle)")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Button("改名") { draftName = pet.state.name; showRenameAlert = true }
                            .font(DS.Typography.micro.weight(.semibold)).foregroundStyle(DS.Palette.accent)
                    }
                    HStack(spacing: DS.Spacing.sm) {
                        statBox("小鱼干", "\(pet.state.fish)")
                        statBox("好感度", "\(pet.state.affection)/\(pet.nextThreshold)")
                        statBox("陪伴", "\(pet.state.totalFocusMinutes)分")
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.08))
                            Rectangle().fill(DS.Palette.brass).frame(width: g.size.width * pet.levelProgress)
                        }
                    }
                    .frame(height: 6)
                    Text("心情 \(pet.state.mood)/100 · 摸头 \(pet.state.petCount) · 喂食 \(pet.state.feedCount) · 连签 \(pet.state.signStreak) 天")
                        .font(DS.Typography.micro).foregroundStyle(DS.Palette.text3)
                }
            }
        }
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(title).font(DS.Typography.micro).foregroundStyle(DS.Palette.text4)
            Text(value).font(DS.Typography.small.monospaced().weight(.bold)).foregroundStyle(DS.Palette.text1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(DS.Spacing.tight)
        .background(Color.white.opacity(0.04))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var actionCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "INTERACT · 伴学互动", tag: "SYNC")
                HStack(spacing: DS.Spacing.sm) {
                    Button { pet.pet(sync: sync, auth: auth) } label: { Text("摸摸头 +5").frame(maxWidth: .infinity, minHeight: 38) }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    Button { pet.feed(sync: sync, auth: auth) } label: { Text("喂小鱼干 -10").frame(maxWidth: .infinity, minHeight: 38) }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    Button { pet.signIn(sync: sync, auth: auth) } label: { Text("每日签到").frame(maxWidth: .infinity, minHeight: 38) }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                }
                HStack {
                    Text(pet.statusNote.isEmpty ? "她会自己找事干（巡逻、洗脸、写笔记、逗小白猫），进度三端同步。" : pet.statusNote)
                        .font(DS.Typography.small).foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button("立即同步") { Task { await pet.syncNow(sync: sync, auth: auth, silent: false) } }
                        .font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.accent)
                }
            }
        }
    }

    private var morphAndModulesCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "MORPH · 形态变身（全无损原画）", tag: pet.currentForm.label)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
                    ForEach(GeminiPetForm.allCases) { f in
                        let on = pet.currentForm == f
                        Button { pet.morph(to: f) } label: {
                            Text(f.label).font(DS.Typography.small.weight(.bold))
                                .foregroundStyle(on ? Color.black : DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? DS.Palette.brass : Color.white.opacity(0.05))
                                .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                LSCardHeader(kicker: "BIG CAT · 星轨大猫 9 动作模组", tag: "HD").padding(.top, DS.Spacing.xs)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
                    ForEach(bigCatActs, id: \.label) { item in
                        Button { pet.startActivity(item.act, forceForm: .bigcat) } label: {
                            Text(item.label).font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(Color(red: 0.48, green: 0.42, blue: 0.94).opacity(0.22))
                                .overlay(Rectangle().stroke(Color(red: 0.65, green: 0.56, blue: 1.0).opacity(0.6), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                LSCardHeader(kicker: "GIRL · 猫娘日常动作模组", tag: "HD").padding(.top, DS.Spacing.xs)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: DS.Spacing.sm)], spacing: DS.Spacing.sm) {
                    ForEach(girlActs, id: \.label) { item in
                        Button { pet.startActivity(item.act, forceForm: .girl) } label: {
                            Text(item.label).font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(Color.white.opacity(0.04))
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Toggle("自主生活（她会自己找事干）", isOn: $pet.autonomousLife)
                    .font(DS.Typography.caption).tint(DS.Palette.brass).padding(.top, DS.Spacing.xs)
                Toggle("在屏幕上显示悬浮星轨猫娘", isOn: $pet.visible)
                    .font(DS.Typography.caption).tint(DS.Palette.brass)
            }
        }
    }

    private var expressionCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "EXPRESSIONS · 原画高清微表情", tag: "04")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.sm), count: 4), spacing: DS.Spacing.sm) {
                    ForEach(exprItems, id: \.key) { item in
                        Button {
                            if item.key == "expr_wink" { pet.pet(sync: sync, auth: auth) }
                            else if item.key == "expr_surprise" { pet.touchEventId += 1; pet.say("呜哇！被你吓了一跳喵！", seconds: 3.0) }
                            else if item.key == "expr_playful" { pet.startActivity(.play, forceForm: .girl) }
                            else { pet.startActivity(.study, forceForm: .girl) }
                        } label: {
                            VStack(spacing: DS.Spacing.xs) {
                                if let img = pet.spriteImage(for: item.key) {
                                    Image(uiImage: img).resizable().scaledToFill().frame(height: 62).clipped()
                                }
                                Text(item.label).font(DS.Typography.micro.weight(.medium)).foregroundStyle(DS.Palette.text2)
                            }
                            .padding(DS.Spacing.xs).background(Color.white.opacity(0.04))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var linesCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "BOND LINES · 已解锁专属台词", tag: "\(pet.state.level)/\(GeminiPetStore.unlockLines.count)")
                ForEach(Array(GeminiPetStore.unlockLines.enumerated()), id: \.offset) { idx, line in
                    let unlocked = idx < pet.state.level
                    Text(unlocked ? "★ \(line)" : "🔒 Lv.\(idx + 1) 好感度升级后解锁专属台词...")
                        .font(DS.Typography.small)
                        .foregroundStyle(unlocked ? DS.Palette.text1 : DS.Palette.text4)
                        .padding(.vertical, DS.Spacing.xs).padding(.leading, DS.Spacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) { Rectangle().fill(unlocked ? DS.Palette.brass : DS.Palette.separator).frame(width: 2) }
                }
            }
        }
    }
}
