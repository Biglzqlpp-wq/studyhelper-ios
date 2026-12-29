import SwiftUI
import UIKit
import WebKit

// MARK: - 1. iOS 原生三层去广告护航观影仓（WKContentRuleList + DOM 净化 + 弹窗拦截）

struct RelaxAdBlockBrowserSheet: View {
    let site: RelaxSiteItem
    @ObservedObject private var relaxStore = RelaxSanctuaryStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var canGoBack: Bool = false
    @State private var canGoForward: Bool = false
    @State private var pageTitle: String = ""
    @State private var currentUrl: String = ""
    @State private var blockedPopups: Int = 0
    @State private var navCommand: RelaxWebCommand? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 精致 PRTS 顶部护航控制条
                HStack(spacing: DS.Spacing.control) {
                    Button {
                        navCommand = .goBack
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(canGoBack ? DS.Palette.text1 : DS.Palette.text3)
                            .frame(width: 30, height: 30)
                    }
                    .disabled(!canGoBack)

                    Button {
                        navCommand = .goForward
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(canGoForward ? DS.Palette.text1 : DS.Palette.text3)
                            .frame(width: 30, height: 30)
                    }
                    .disabled(!canGoForward)

                    Button {
                        navCommand = .reload
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text2)
                            .frame(width: 30, height: 30)
                    }

                    Spacer()

                    Button {
                        DSHaptics.tap()
                        relaxStore.adBlockEnabled.toggle()
                        navCommand = .reload
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            Image(systemName: relaxStore.adBlockEnabled ? "shield.checkered" : "shield.slash")
                                .font(DS.Typography.micro.weight(.bold))
                            Text(relaxStore.adBlockEnabled ? "去广告 ON" : "去广告 OFF")
                                .font(DS.Typography.micro.weight(.bold))
                            if blockedPopups > 0 && relaxStore.adBlockEnabled {
                                Text("·\(blockedPopups)")
                                    .font(DS.Typography.micro.monospaced().weight(.bold))
                            }
                        }
                        .foregroundStyle(relaxStore.adBlockEnabled ? DS.Palette.success : DS.Palette.text3)
                        .padding(.horizontal, DS.Spacing.sm)
                        .frame(height: 28)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(relaxStore.adBlockEnabled ? DS.Palette.success.opacity(0.6) : DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if let u = URL(string: currentUrl.isEmpty ? site.url : currentUrl) {
                        Link(destination: u) {
                            Image(systemName: "safari")
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                                .frame(width: 30, height: 30)
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.vertical, DS.Spacing.tight)
                .background(DS.Palette.canvas)
                .overlay(Rectangle().frame(height: 1).foregroundStyle(DS.Palette.separator), alignment: .bottom)

                RelaxAdBlockWebViewRepresentable(
                    initialUrl: site.url,
                    adBlockEnabled: relaxStore.adBlockEnabled,
                    command: $navCommand,
                    canGoBack: $canGoBack,
                    canGoForward: $canGoForward,
                    pageTitle: $pageTitle,
                    currentUrl: $currentUrl,
                    blockedPopups: $blockedPopups
                )
            }
            .background(DS.Palette.canvas)
            .navigationTitle(pageTitle.isEmpty ? site.name : pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
    }
}

enum RelaxWebCommand: Equatable {
    case goBack
    case goForward
    case reload
}

private struct RelaxAdBlockWebViewRepresentable: UIViewRepresentable {
    let initialUrl: String
    let adBlockEnabled: Bool
    @Binding var command: RelaxWebCommand?
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var pageTitle: String
    @Binding var currentUrl: String
    @Binding var blockedPopups: Int

    private static let adBlockJsonRules: String = """
    [
      {"trigger":{"url-filter":".*(doubleclick\\.net|googlesyndication\\.com|googleadservices\\.com|pos\\.baidu\\.com|cpro\\.baidu\\.com|dup\\.baidustatic\\.com|tanx\\.com|alimama\\.com|mmstat\\.com|gdt\\.qq\\.com|popads\\.net|propellerads\\.com|exoclick\\.com|taboola\\.com|outbrain\\.com|criteo\\.com|mgid\\.com|adsterra\\.com).*"},"action":{"type":"block"}},
      {"trigger":{"url-filter":".*"},"action":{"type":"css-display-none","selector":"ins.adsbygoogle, [id^='google_ads'], [class*='ad-banner'], [class*='float-ad'], [class*='popup-ad'], .bili-video-card__info--ad, .ad-report, .banner-ad, .app-download-banner"}}
    ]
    """

    private static let domCleanupJs: String = """
    (function(){
      if (window.__IOS_ADBLOCK_INJECTED__) return;
      window.__IOS_ADBLOCK_INJECTED__ = true;
      var st = document.createElement('style');
      st.textContent = "ins.adsbygoogle,[id^='google_ads'],[class*='ad-banner'],[class*='float-ad'],[class*='popup-ad'],.bili-video-card__info--ad,.ad-report,.banner-ad,.app-download-banner{display:none!important;height:0!important;overflow:hidden!important;}";
      (document.head || document.documentElement).appendChild(st);
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.backgroundColor = UIColor(DS.Palette.canvas)
        web.isOpaque = false
        context.coordinator.webView = web
        context.coordinator.applyAdBlock(enabled: adBlockEnabled, thenLoad: initialUrl)
        return web
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastAdBlock != adBlockEnabled {
            context.coordinator.applyAdBlock(enabled: adBlockEnabled, thenLoad: nil)
        }
        if let cmd = command {
            DispatchQueue.main.async { self.command = nil }
            switch cmd {
            case .goBack: if webView.canGoBack { webView.goBack() }
            case .goForward: if webView.canGoForward { webView.goForward() }
            case .reload: webView.reload()
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: RelaxAdBlockWebViewRepresentable
        weak var webView: WKWebView?
        var lastAdBlock: Bool = false

        init(parent: RelaxAdBlockWebViewRepresentable) {
            self.parent = parent
        }

        func applyAdBlock(enabled: Bool, thenLoad urlStr: String?) {
            lastAdBlock = enabled
            guard let web = webView else { return }
            let ucc = web.configuration.userContentController
            ucc.removeAllContentRuleLists()
            ucc.removeAllUserScripts()

            let finishLoad: () -> Void = {
                if let s = urlStr, let u = URL(string: s) {
                    web.load(URLRequest(url: u))
                }
            }

            if !enabled {
                finishLoad()
                return
            }

            let script = WKUserScript(source: RelaxAdBlockWebViewRepresentable.domCleanupJs, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            ucc.addUserScript(script)

            WKContentRuleListStore.default()?.compileContentRuleList(
                forIdentifier: "todayos.ios.adblock.v1",
                encodedContentRuleList: RelaxAdBlockWebViewRepresentable.adBlockJsonRules
            ) { list, _ in
                DispatchQueue.main.async {
                    if let list = list {
                        ucc.add(list)
                    }
                    finishLoad()
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.canGoBack = webView.canGoBack
                self.parent.canGoForward = webView.canGoForward
                self.parent.pageTitle = webView.title ?? ""
                self.parent.currentUrl = webView.url?.absoluteString ?? ""
            }
        }

        // 拦截广告新弹窗，合法链接在当前护航仓内打开
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                let low = url.absoluteString.lowercased()
                let adHits = ["doubleclick", "googlesyndication", "pos.baidu", "tanx.com", "popads", "propellerads", "exoclick", "adsterra"]
                if parent.adBlockEnabled && adHits.contains(where: { low.contains($0) }) {
                    DispatchQueue.main.async { self.parent.blockedPopups += 1 }
                    return nil
                }
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}

// MARK: - 2. 灵感速记抽屉弹窗（IdeaSparkSheet）

struct IdeaSparkSheet: View {
    @ObservedObject private var ideaStore = IdeaSparkStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTag: IdeaSparkTag = .spark
    @State private var filterTag: IdeaSparkTag? = nil
    @State private var inputText: String = ""
    @State private var searchText: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    if ideaStore.storageIssue {
                        Text("本机记录格式或存储异常，已暂停写入。请核对备份。").font(DS.Typography.small)
                    } else if ideaStore.canImport {
                        Button("确认旧版灵感属于我，导入当前账号") {
                            ideaStore.importPrevious()
                        }.buttonStyle(LSButtonStyle(kind:.ghost))
                    }
                    // 输入区卡片
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.control) {
                            Text("IDEA SPARK // 随时秒记一闪念")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.tight) {
                                    ForEach(IdeaSparkTag.allCases) { tag in
                                        let active = selectedTag == tag
                                        Button {
                                            DSHaptics.tap()
                                            selectedTag = tag
                                        } label: {
                                            Text(tag.label)
                                                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                                .foregroundStyle(active ? Color.black : DS.Palette.text2)
                                                .padding(.horizontal, DS.Spacing.control)
                                                .frame(height: 30)
                                                .background(active ? DS.Palette.brass : DS.Palette.canvas)
                                                .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            TextField("记下此刻的奇思妙想、作文金句、解题顿悟或番剧台词…", text: $inputText, axis: .vertical)
                                .lineLimit(3...6)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text1)
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                            Button {
                                guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                DSHaptics.success()
                                ideaStore.add(text: inputText, tag: selectedTag)
                                inputText = ""
                            } label: {
                                Label("秒存灵感", systemImage: "bolt.fill")
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }

                    // 搜索与筛选
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        TextField("搜索历史灵感…", text: $searchText)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(.horizontal, DS.Spacing.control)
                            .frame(height: 36)
                            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DS.Spacing.tight) {
                                filterChip(title: "全部 (\(ideaStore.items.count))", active: filterTag == nil) {
                                    filterTag = nil
                                }
                                ForEach(IdeaSparkTag.allCases) { tag in
                                    filterChip(title: tag.label, active: filterTag == tag) {
                                        filterTag = tag
                                    }
                                }
                            }
                        }
                    }

                    // 灵感卡片列表
                    let list = ideaStore.sortedItems(filter: filterTag, keyword: searchText)
                    if list.isEmpty {
                        DSCard(padding: DS.Layout.gutter) {
                            Text("还没有记录灵感，写下一条作文金句、解题顿悟或看番台词吧。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    } else {
                        ForEach(list) { item in
                            DSCard(padding: DS.Spacing.md) {
                                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                    HStack {
                                        Text(item.tag.label)
                                            .font(DS.Typography.micro.weight(.semibold))
                                            .foregroundStyle(DS.Palette.brass)
                                        Spacer()
                                        Text(formatDate(item.createdAt))
                                            .font(DS.Typography.micro.monospaced())
                                            .foregroundStyle(DS.Palette.text3)
                                    }

                                    Text(item.text)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.text1)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: DS.Spacing.md) {
                                        Button {
                                            DSHaptics.tap()
                                            ideaStore.togglePin(id: item.id)
                                        } label: {
                                            Text(item.isPinned ? "★ 已置顶" : "☆ 置顶")
                                                .font(DS.Typography.small)
                                                .foregroundStyle(item.isPinned ? DS.Palette.brass : DS.Palette.text3)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            DSHaptics.tap()
                                            UIPasteboard.general.string = item.text
                                        } label: {
                                            Text("复制")
                                                .font(DS.Typography.small)
                                                .foregroundStyle(DS.Palette.text2)
                                        }
                                        .buttonStyle(.plain)

                                        Spacer()

                                        Button {
                                            DSHaptics.tap()
                                            ideaStore.remove(id: item.id)
                                        } label: {
                                            Text("删除")
                                                .font(DS.Typography.small)
                                                .foregroundStyle(DS.Palette.text3)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .overlay(
                                Rectangle()
                                    .frame(width: item.isPinned ? 3 : 0)
                                    .foregroundStyle(DS.Palette.brass),
                                alignment: .leading
                            )
                        }
                    }
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas)
            .navigationTitle("灵感速记本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.black : DS.Palette.text2)
                .padding(.horizontal, DS.Spacing.sm)
                .frame(height: 28)
                .background(active ? DS.Palette.brass : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func formatDate(_ ts: TimeInterval) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
}

// MARK: - 3. 固定攻关知识点管理弹窗（KnowledgeRaidManagerSheet）

struct KnowledgeRaidManagerSheet: View {
    @ObservedObject private var raidStore = KnowledgeRaidStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var subject: String = "数学"
    @State private var topic: String = ""
    @State private var note: String = ""
    @State private var targetRounds: Int = 5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    if raidStore.storageIssue {
                        Text("本机记录格式或存储异常，已暂停写入。请核对备份。").font(DS.Typography.small)
                    } else if raidStore.canImport {
                        Button("确认旧版攻关清单属于我，导入当前账号") {
                            raidStore.importPrevious()
                        }.buttonStyle(LSButtonStyle(kind:.ghost))
                    }
                    DSCard(padding: DS.Layout.gutter) {
                        VStack(alignment: .leading, spacing: DS.Spacing.control) {
                            Text("设定新固定攻关知识点")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.brass)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Spacing.tight) {
                                    ForEach(KnowledgeRaidStore.subjects, id: \.self) { sub in
                                        let active = subject == sub
                                        Button {
                                            DSHaptics.tap()
                                            subject = sub
                                        } label: {
                                            Text(sub)
                                                .font(.system(size: 12, weight: active ? .bold : .medium))
                                                .foregroundStyle(active ? Color.black : DS.Palette.text2)
                                                .padding(.horizontal, DS.Spacing.control)
                                                .frame(height: 30)
                                                .background(active ? DS.Palette.brass : DS.Palette.canvas)
                                                .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            TextField("知识点名称（如：电磁感应双杆模型）", text: $topic)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text1)
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                            TextField("核心卡壳点 / 破题口诀（可选）", text: $note)
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text1)
                                .padding(DS.Spacing.control)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                            Stepper("目标攻关轮次：\(targetRounds) 轮", value: $targetRounds, in: 1...30)
                                .font(DS.Typography.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text1)

                            Button {
                                guard !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                DSHaptics.success()
                                raidStore.add(subject: subject, topic: topic, note: note, targetRounds: targetRounds)
                                topic = ""
                                note = ""
                            } label: {
                                Label("保存并锁定为当前主攻", systemImage: "target")
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }

                    Text("全部攻关清单 (\(raidStore.items.count))")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.text2)

                    ForEach(raidStore.items) { item in
                        DSCard(padding: DS.Spacing.md) {
                            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                                HStack {
                                    Text(item.subject)
                                        .font(DS.Typography.micro.weight(.bold))
                                        .foregroundStyle(DS.Palette.brass)
                                        .padding(.horizontal, DS.Spacing.tight)
                                        .padding(.vertical, DS.Spacing.xxs)
                                        .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.5), lineWidth: 1))
                                    Text(item.topic)
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    Spacer()
                                    Text("\(item.doneRounds)/\(item.targetRounds)")
                                        .font(DS.Typography.small.monospaced().weight(.bold))
                                        .foregroundStyle(DS.Palette.brass)
                                }

                                if !item.note.isEmpty {
                                    Text(item.note)
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text3)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(DS.Palette.separator)
                                        Rectangle().fill(DS.Palette.brass).frame(width: geo.size.width * item.progressRatio)
                                    }
                                }
                                .frame(height: 4)

                                HStack(spacing: DS.Spacing.control) {
                                    if item.isLocked {
                                        Text("★ 当前锁定主攻")
                                            .font(DS.Typography.small.weight(.bold))
                                            .foregroundStyle(DS.Palette.brass)
                                    } else {
                                        Button("锁定为主攻") {
                                            DSHaptics.tap()
                                            raidStore.lock(id: item.id)
                                        }
                                        .font(DS.Typography.small.weight(.semibold))
                                        .foregroundStyle(DS.Palette.text1)
                                    }

                                    Button("+1 打卡") {
                                        DSHaptics.success()
                                        raidStore.incrementRound(id: item.id)
                                    }
                                    .font(DS.Typography.small.weight(.semibold))
                                    .foregroundStyle(DS.Palette.success)

                                    Spacer()

                                    Button("删除") {
                                        DSHaptics.tap()
                                        raidStore.remove(id: item.id)
                                    }
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                                }
                            }
                        }
                    }
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas)
            .navigationTitle("固定攻关知识点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
    }
}
