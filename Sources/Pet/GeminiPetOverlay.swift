import SwiftUI

/// 全局可拖拽吸边悬浮猫娘小宠（叠在 RootTabView 顶层，不拦截空白区域触控）。
struct GeminiPetOverlay: View {
    @ObservedObject private var pet = GeminiPetStore.shared
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore

    @State private var posX: CGFloat = 0
    @State private var posY: CGFloat = 0
    @State private var positioned = false
    @State private var dragDelta: CGSize = .zero
    @State private var breathe = false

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
                                        dragDelta = v.translation
                                    }
                                    .onEnded { v in
                                        let rawX = clampedX(posX + v.translation.width, in: geo.size)
                                        let rawY = clampedY(posY + v.translation.height, in: geo.size)
                                        // 松手自动轻吸附到左/右安全边
                                        let snappedX: CGFloat = rawX < geo.size.width / 2 ? 64 : (geo.size.width - 64)
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                            posX = snappedX
                                            posY = rawY
                                            dragDelta = .zero
                                        }
                                    }
                            )
                    }
                }
                .onAppear {
                    if !positioned {
                        posX = max(64, geo.size.width - 64)
                        posY = max(140, geo.size.height - 178)
                        positioned = true
                    }
                    withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                        breathe = true
                    }
                    Task { await pet.syncNow(sync: sync, auth: auth, silent: true) }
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

    private func clampedX(_ x: CGFloat, in size: CGSize) -> CGFloat {
        max(56, min(size.width - 56, x))
    }

    private func clampedY(_ y: CGFloat, in size: CGSize) -> CGFloat {
        max(108, min(size.height - 132, y))
    }

    private var floatingPetView: some View {
        VStack(spacing: 4) {
            if !pet.bubbleText.isEmpty {
                Text(pet.bubbleText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 0.94, green: 0.96, blue: 0.99))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: 186, alignment: .leading)
                    .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.95))
                    .overlay(Rectangle().stroke(DS.Palette.brass, lineWidth: 1))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(DS.Palette.brass).frame(width: 3)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            ZStack {
                if let img = pet.spriteImage(for: pet.currentPose.rawValue) {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 110, height: 110)
                        .offset(y: breathe ? -4 : 0)
                } else {
                    Rectangle()
                        .fill(DS.Palette.accent)
                        .frame(width: 60, height: 60)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                pet.pet(sync: sync, auth: auth)
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                DSHaptics.tap()
                pet.showSheet = true
            }

            HStack(spacing: 4) {
                miniActionButton("档案") { pet.showSheet = true }
                miniActionButton("喂鱼") { pet.feed(sync: sync, auth: auth) }
                miniActionButton("收起") { pet.collapsed = true }
            }
            .padding(3)
            .background(Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.92))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func miniActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.Palette.text2)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    private var collapsedPill: some View {
        Button {
            DSHaptics.tap()
            pet.collapsed = false
            pet.say("喵呜~ 我回来陪你学习啦！", seconds: 3.0)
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

/// 星轨猫娘伴学养成档案页（可在浮层长按/点「档案」弹出，也可从「我的」工作台进入）。
struct GeminiPetHubPage: View {
    @ObservedObject private var pet = GeminiPetStore.shared
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @State private var showRenameAlert = false
    @State private var draftName = ""

    var body: some View {
        LSPage(no: "PET", en: "STARRAIL CATGIRL", title: pet.state.name,
               subtitle: "Win 独立桌宠 · FocusLock · iOS 三端共享小鱼干与好感度。",
               sideTop: "LV.\(pet.state.level)", sideBottom: "\(pet.state.fish) FISH", back: true) {

            heroCard
            actionCard
            poseAndToggleCard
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
                    if let img = pet.spriteImage(for: pet.currentPose.rawValue) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(6)
                    }
                }
                .frame(width: 118, height: 132)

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

                    HStack(spacing: 10) {
                        statBox("小鱼干", "\(pet.state.fish)")
                        statBox("好感度", "\(pet.state.affection)/\(pet.nextThreshold)")
                        statBox("陪伴专注", "\(pet.state.totalFocusMinutes)分")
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
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(DS.Palette.text4)
            Text(value).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(DS.Palette.text1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(Color.white.opacity(0.04))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var actionCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "INTERACT · 伴学互动", tag: "SYNC")
                HStack(spacing: 8) {
                    Button {
                        pet.pet(sync: sync, auth: auth)
                    } label: {
                        Text("摸摸头 +5").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))

                    Button {
                        pet.feed(sync: sync, auth: auth)
                    } label: {
                        Text("喂小鱼干 -10").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))

                    Button {
                        pet.signIn(sync: sync, auth: auth)
                    } label: {
                        Text("每日签到").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                HStack {
                    Text(pet.statusNote.isEmpty ? "专注学习会自动发放小鱼干，三端进度自动同步。" : pet.statusNote)
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button("立即同步") {
                        Task { await pet.syncNow(sync: sync, auth: auth, silent: false) }
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
                }
            }
        }
    }

    private var poseAndToggleCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "POSE & DISPLAY · 姿态与悬浮开关", tag: pet.currentPose.rawValue.uppercased())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                    ForEach(GeminiPetPose.allCases) { p in
                        let on = pet.currentPose == p
                        Button {
                            DSHaptics.tap()
                            pet.setPose(p)
                        } label: {
                            Text(p.label)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(on ? Color.black : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(on ? DS.Palette.brass : Color.white.opacity(0.05))
                                .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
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
