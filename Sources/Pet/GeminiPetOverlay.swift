import SwiftUI

private struct PetSparkParticle: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    let dx: CGFloat
    let dy: CGFloat
    let rot: Double
}

/// 全局 Q 弹软体悬浮星轨猫娘（真弹簧压扁回弹 + 拖拽惯性甩尾 + 星光粒子 + 一键变身大猫/小猫/猫饼）。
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

    // 软体 Q 弹弹簧参数（锚点在脚底中心，压扁贴地、回弹果冻感十足！）
    @State private var scaleX: CGFloat = 1.0
    @State private var scaleY: CGFloat = 1.0
    @State private var jumpY: CGFloat = 0
    @State private var spinDeg: Double = 0
    @State private var breathe = false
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
                            .position(
                                x: clampedX(posX + dragDelta.width, in: geo.size),
                                y: clampedY(posY + dragDelta.height, in: geo.size)
                            )
                            .gesture(
                                DragGesture(minimumDistance: 6)
                                    .onChanged { v in
                                        if !isDragging {
                                            isDragging = true
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.55)) {
                                                scaleX = 0.92
                                                scaleY = 1.10
                                            }
                                        }
                                        let vx = v.translation.width - dragDelta.width
                                        dragDelta = v.translation
                                        let nextTilt = max(-22, min(22, Double(-vx) * 1.25))
                                        withAnimation(.interpolatingSpring(stiffness: 180, damping: 14)) {
                                            dragTilt = nextTilt
                                        }
                                    }
                                    .onEnded { v in
                                        isDragging = false
                                        let rawX = clampedX(posX + v.translation.width, in: geo.size)
                                        let rawY = clampedY(posY + v.translation.height, in: geo.size)
                                        let snappedX: CGFloat = rawX < geo.size.width / 2 ? 68 : (geo.size.width - 68)
                                        withAnimation(.spring(response: 0.36, dampingFraction: 0.64)) {
                                            posX = snappedX
                                            posY = rawY
                                            dragDelta = .zero
                                            dragTilt = 0
                                        }
                                        runSquish(sx: 1.22, sy: 0.80, withJump: false)
                                    }
                            )
                    }
                }
                .onAppear {
                    if !positioned {
                        posX = max(68, geo.size.width - 68)
                        posY = max(140, geo.size.height - 182)
                        positioned = true
                    }
                    withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                        breathe = true
                    }
                    Task { await pet.syncNow(sync: sync, auth: auth, silent: true) }
                }
                .onChange(of: pet.squishEventId) { _ in
                    runSquish(sx: 1.24, sy: 0.78, withJump: true)
                    triggerSparks(hearts: pet.burstHearts)
                }
                .onChange(of: pet.spinEventId) { _ in
                    runSpinMorph()
                    triggerSparks(hearts: false)
                }
                .onChange(of: pet.stretchEventId) { _ in
                    runStretch()
                }
            }
        }
        .sheet(isPresented: $pet.showSheet) {
            NavigationStack {
                GeminiPetHubPage()
            }
            .environmentObject(sync)
            .environmentObject(auth)
            .preferredColorScheme(.dark)
        }
    }

    private func runSquish(sx: CGFloat, sy: CGFloat, withJump: Bool) {
        let extra: CGFloat = (pet.currentForm == .catKitten || pet.currentForm == .catLoaf) ? 1.15 : 1.0
        let tx = 1 + (sx - 1) * extra
        let ty = 1 + (sy - 1) * extra
        withAnimation(.interpolatingSpring(stiffness: 340, damping: 12)) {
            scaleX = tx
            scaleY = ty
            if withJump { jumpY = -16 }
        }
        Task {
            try? await Task.sleep(nanoseconds: 110_000_000)
            withAnimation(.interpolatingSpring(stiffness: 210, damping: 9.5)) {
                scaleX = 1.0
                scaleY = 1.0
                jumpY = 0
            }
        }
    }

    private func runSpinMorph() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
            scaleX = 0.25
            scaleY = 0.25
            spinDeg += 360
            jumpY = -22
        }
        Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            withAnimation(.interpolatingSpring(stiffness: 185, damping: 8.5)) {
                scaleX = 1.0
                scaleY = 1.0
                jumpY = 0
            }
        }
    }

    private func runStretch() {
        withAnimation(.easeInOut(duration: 0.35)) {
            scaleX = 0.88
            scaleY = 1.16
        }
        Task {
            try? await Task.sleep(nanoseconds: 850_000_000)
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
            return PetSparkParticle(
                symbol: syms[i % syms.count],
                color: cols[i % cols.count],
                dx: cos(ang) * dist,
                dy: sin(ang) * dist - 22,
                rot: Double.random(in: -90...90)
            )
        }
        withAnimation(.easeOut(duration: 0.62)) {
            sparkExpanded = true
        }
        Task {
            try? await Task.sleep(nanoseconds: 660_000_000)
            sparks = []
        }
    }

    private func clampedX(_ x: CGFloat, in size: CGSize) -> CGFloat {
        max(60, min(size.width - 60, x))
    }

    private func clampedY(_ y: CGFloat, in size: CGSize) -> CGFloat {
        max(108, min(size.height - 134, y))
    }

    private var floatingPetView: some View {
        let baseScale = pet.currentForm.displayScale
        return VStack(spacing: 4) {
            if !pet.bubbleText.isEmpty {
                Text(pet.bubbleText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 0.94, green: 0.96, blue: 0.99))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 192, alignment: .leading)
                    .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.95))
                    .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(DS.Palette.brass).frame(width: 3)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            ZStack {
                Ellipse()
                    .fill(Color(red: 0.50, green: 0.42, blue: 0.94).opacity(0.32))
                    .frame(width: 68 * baseScale, height: 10)
                    .offset(y: 52)
                    .scaleEffect(x: max(0.6, 1.0 + jumpY / 90.0), y: 1.0)

                if let img = pet.spriteImage(for: pet.activeSpriteKey) ?? pet.spriteImage(for: "hero") {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 118, height: 118)
                        .scaleEffect(x: scaleX * baseScale, y: scaleY * baseScale, anchor: .bottom)
                        .rotationEffect(.degrees(dragTilt + (breathe ? 2.1 : -2.1) + spinDeg), anchor: .bottom)
                        .offset(y: (breathe ? -3.5 : 0) + jumpY)
                } else {
                    Rectangle().fill(DS.Palette.accent).frame(width: 60, height: 60)
                }

                ForEach(sparks) { sp in
                    Text(sp.symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(sp.color)
                        .offset(x: sparkExpanded ? sp.dx : 0, y: sparkExpanded ? sp.dy : 0)
                        .rotationEffect(.degrees(sparkExpanded ? sp.rot : 0))
                        .opacity(sparkExpanded ? 0 : 1)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: 124, height: 124)
            .contentShape(Rectangle())
            .onTapGesture {
                pet.pet(sync: sync, auth: auth)
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                DSHaptics.tap()
                pet.showSheet = true
            }

            HStack(spacing: 3) {
                miniActionButton("变身", tint: Color(red: 0.78, green: 0.70, blue: 1.0)) { pet.cycleForm() }
                miniActionButton("档案", tint: DS.Palette.text2) { pet.showSheet = true }
                miniActionButton("喂鱼", tint: DS.Palette.text2) { pet.feed(sync: sync, auth: auth) }
                miniActionButton("收起", tint: DS.Palette.text3) { pet.collapsed = true }
            }
            .padding(3)
            .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.92))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func miniActionButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    private var collapsedPill: some View {
        Button {
            DSHaptics.tap()
            pet.collapsed = false
            pet.say("喵呜~ 我弹回来陪你学习啦！", seconds: 3.0)
        } label: {
            HStack(spacing: 6) {
                if let av = pet.spriteImage(for: "avatar") {
                    Image(uiImage: av)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                }
                Text("星轨猫娘")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.text1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.95))
            .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1))
            .overlay(alignment: .leading) {
                Rectangle().fill(DS.Palette.brass).frame(width: 3)
            }
        }
        .buttonStyle(.plain)
    }
}

/// 星轨猫娘伴学养成档案 & 形态变身页（支持 4 形态变身 + 10 动作 + 4 原画高清微表情）。
struct GeminiPetHubPage: View {
    @ObservedObject private var pet = GeminiPetStore.shared
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @State private var showRenameAlert = false
    @State private var draftName = ""

    private let exprItems: [(key: String, label: String)] = [
        ("expr_normal", "普通"),
        ("expr_wink", "Wink 微笑"),
        ("expr_surprise", "惊讶"),
        ("expr_playful", "俏皮戳脸")
    ]

    var body: some View {
        LSPage(no: "PET", en: "STARRAIL CATGIRL v2", title: pet.state.name,
               subtitle: "60fps Q弹软体 · 猫娘/大猫/小猫变身 · 三端共享小鱼干与好感度。",
               sideTop: "LV.\(pet.state.level)", sideBottom: "\(pet.state.fish) FISH", back: true) {

            heroCard
            actionCard
            formAndPoseCard
            expressionCard
            linesCard
        }
        .task {
            await pet.syncNow(sync: sync, auth: auth, silent: true)
        }
        .alert("给星轨猫娘改名", isPresented: $showRenameAlert) {
            TextField("输入专属昵称", text: $draftName)
            Button("取消", role: .cancel) { }
            Button("确定") { pet.rename(draftName, sync: sync, auth: auth) }
        }
    }

    private var heroCard: some View {
        DSCard(padding: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Rectangle()
                        .fill(Color(red: 0.08, green: 0.10, blue: 0.15))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    if let img = pet.spriteImage(for: pet.activeSpriteKey) ?? pet.spriteImage(for: "hero") {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                    }
                }
                .frame(width: 120, height: 134)
                .onTapGesture { pet.pet(sync: sync, auth: auth) }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("LV.\(pet.state.level) · \(pet.levelTitle)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Button("改名") {
                            draftName = pet.state.name
                            showRenameAlert = true
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.accent)
                    }

                    HStack(spacing: 8) {
                        statBox("小鱼干", "\(pet.state.fish)")
                        statBox("好感度", "\(pet.state.affection)/\(pet.nextThreshold)")
                        statBox("陪伴", "\(pet.state.totalFocusMinutes)分")
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.08))
                            Rectangle()
                                .fill(DS.Palette.brass)
                                .frame(width: g.size.width * pet.levelProgress)
                        }
                    }
                    .frame(height: 6)

                    Text("心情 \(pet.state.mood)/100 · 摸头 \(pet.state.petCount) · 喂食 \(pet.state.feedCount) · 连签 \(pet.state.signStreak) 天")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(DS.Palette.text4)
            Text(value).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(DS.Palette.text1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(Color.white.opacity(0.04))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var actionCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "INTERACT · Q 弹互动与趣味动作", tag: "SYNC")
                HStack(spacing: 8) {
                    Button { pet.pet(sync: sync, auth: auth) } label: {
                        Text("Q弹摸头 +5").frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))

                    Button { pet.feed(sync: sync, auth: auth) } label: {
                        Text("喂小鱼干 -10").frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button { pet.signIn(sync: sync, auth: auth) } label: {
                        Text("每日签到").frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                HStack(spacing: 8) {
                    Button { pet.triggerSpinHop() } label: {
                        Text("转圈星光跳").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button { pet.triggerStretch() } label: {
                        Text("软绵伸懒腰").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button { Task { await pet.syncNow(sync: sync, auth: auth, silent: false) } } label: {
                        Text("立即同步").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                Text(pet.statusNote.isEmpty ? "点击悬浮猫娘摸头，拖拽会柔顺甩尾，点「变身」秒切大猫 / 小猫。" : pet.statusNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DS.Palette.brass)
            }
        }
    }

    private var formAndPoseCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "MORPH · 一键形态变身（猫娘 / 大猫 / 小猫 / 猫饼）", tag: pet.currentForm.label)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
                    ForEach(GeminiPetForm.allCases) { f in
                        let on = pet.currentForm == f
                        Button {
                            pet.morph(to: f)
                        } label: {
                            Text(f.label)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(on ? Color.black : DS.Palette.text1)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? DS.Palette.brass : Color.white.opacity(0.05))
                                .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                LSCardHeader(kicker: "POSE · 人形态动作切换", tag: pet.currentPose.label)
                    .padding(.top, 4)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                    ForEach(GeminiPetPose.allCases) { p in
                        let on = pet.currentForm == .girl && pet.currentPose == p
                        Button {
                            DSHaptics.tap()
                            pet.setPose(p)
                        } label: {
                            Text(p.label)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(on ? Color.white : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(on ? Color(red: 0.48, green: 0.42, blue: 0.94).opacity(0.55) : Color.white.opacity(0.04))
                                .overlay(Rectangle().stroke(on ? Color(red: 0.65, green: 0.56, blue: 1.0) : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Toggle("在屏幕上显示悬浮星轨猫娘", isOn: $pet.visible)
                    .font(.system(size: 13))
                    .tint(DS.Palette.brass)
                    .padding(.top, 4)
            }
        }
    }

    private var expressionCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "EXPRESSIONS · 原画高清微表情互动", tag: "04")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(exprItems, id: \.key) { item in
                        Button {
                            if item.key == "expr_wink" { pet.pet(sync: sync, auth: auth) }
                            else if item.key == "expr_surprise" {
                                pet.squishEventId += 1
                                pet.say("呜哇！被你吓了一跳喵！", seconds: 3.2)
                            } else if item.key == "expr_playful" {
                                pet.setPose(.charm)
                                pet.say("哼哼~ 猜猜我下一秒会变成大猫还是小猫？", seconds: 3.4)
                            } else {
                                pet.setPose(.hero)
                                pet.say("星轨就绪，今天也请多指教啦~", seconds: 3.2)
                            }
                        } label: {
                            VStack(spacing: 4) {
                                if let img = pet.spriteImage(for: item.key) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(height: 62)
                                        .clipped()
                                }
                                Text(item.label)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(DS.Palette.text2)
                            }
                            .padding(4)
                            .background(Color.white.opacity(0.04))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var linesCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                LSCardHeader(kicker: "BOND LINES · 已解锁专属台词", tag: "\(pet.state.level)/\(GeminiPetStore.unlockLines.count)")
                ForEach(Array(GeminiPetStore.unlockLines.enumerated()), id: \.offset) { idx, line in
                    let unlocked = idx < pet.state.level
                    Text(unlocked ? "★ \(line)" : "🔒 Lv.\(idx + 1) 好感度升级后解锁专属台词...")
                        .font(.system(size: 12))
                        .foregroundStyle(unlocked ? DS.Palette.text1 : DS.Palette.text4)
                        .padding(.vertical, 4)
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(unlocked ? DS.Palette.brass : DS.Palette.separator)
                                .frame(width: 2)
                        }
                }
            }
        }
    }
}
