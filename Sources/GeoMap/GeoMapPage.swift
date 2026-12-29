import SwiftUI
import WebKit

/// 双端共用离线图层、格网、剖面和题目。区域条目仍从原生资料库读取。
struct GeoMapPage: View {
    @Environment(\.studyAllowsMotion) private var allowsMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var local: LocalStore
    @AppStorage("todayos.ui.style") private var uiStyle = StudyUIStyle.bento
    @StateObject private var regions = GeoDataStore()
    @State private var selection: GeoSelection?
    @State private var notice: String?
    @State private var failed = false
    @State private var attempt = 0
    var initialTopic: Int? = nil
    var reviewErrors = false
    var initialQuestion: Int? = nil
    @State private var showTimer = false
    @State private var answersRevision = 0
    @ObservedObject private var studio = StudyStudioStore.shared

    private var continents: [GeoRegion] { regions.regionFiles.compactMap { $0.continent } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Label("返回", systemImage: "chevron.left").frame(minHeight: 40)
                }
                Spacer()
                Menu {
                    ForEach(continents) { region in
                        Button(region.name) { selection = GeoSelection(region: region, continent: nil) }
                    }
                } label: {
                    Label("区域资料", systemImage: "map").frame(minHeight: 40)
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, DS.Layout.gutter)
            .foregroundStyle(DS.Palette.text1)
            if let notice {
                HStack {
                    Text(notice).font(.footnote).foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Button("知道了") { self.notice = nil }.font(.footnote)
                }.padding(.horizontal, DS.Layout.gutter).padding(.bottom, DS.Spacing.sm)
            }
            if failed {
                Spacer()
                ContentUnavailableView {
                    Label("地图加载失败", systemImage: "globe.asia.australia")
                } description: {
                    Text("可重新载入离线地图，或从右上角查看区域资料。")
                } actions: {
                    Button("重新载入") { attempt += 1; failed = false }
                }
                Spacer()
            } else {
                OfflineStudyAtlas(scope: local.spaceFileToken, light: scheme == .light, uiStyle: uiStyle, motionEnabled: allowsMotion,
                                  topic: initialTopic,
                                  review: reviewErrors, question: initialQuestion, revision: answersRevision,
                                  onTimed: startPractice, onFailure: { failed = true }, onRegion: openRegion)
                    .id(local.spaceFileToken + "-\(attempt)")
            }
        }
        .background(LSBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selection) { selected in
            GeoRegionDetailView(selection: selected, store: regions)
        }
        .sheet(isPresented: $showTimer, onDismiss: { answersRevision += 1 }) {
            StudioSheet(target: .timer("drill"))
        }
        .onChange(of: local.spaceID) { _, _ in selection = nil; notice = nil; showTimer = false }
    }

    private func startPractice(_ topic: Int) {
        studio.activate(local)
        if let s = studio.active {
            if studio.presentedCount > 0 { dismiss() }
            else if s.isDrill { showTimer = true }
            else { notice = "正在计时，先完成当前段再练习。" }
            return
        }
        if studio.bank(subject: "地理", topic: topic, store: local) {
            notice = nil
            showTimer = true
        } else { notice = studio.notice }
    }

    private func openRegion(_ point: GeoCoordinate, height: Double) {
        guard height >= -20, let match = GeoRegionLookup.selection(at: point, store: regions) else {
            notice = "附近没有可匹配条目，可从「区域资料」手动查找。"
            return
        }
        notice = nil
        selection = match
    }
}

enum GeographyPractice {
    static func key(_ scope: String) -> String { "today.geo.answers.v2." + scope }
    static func keys(_ value: Any?) -> [String] {
        guard let items = value as? [String] else { return [] }
        return Set(items.prefix(27).filter { $0.count == 3 && $0.range(of: "^[0-8]-[0-2]$", options: .regularExpression) != nil }).sorted()
    }
    static func places(_ values: Any?) -> [Int] {
        Array((values as? [Int] ?? []).prefix(9)).map { (-1...1).contains($0) ? $0 : 0 }
    }
    static func grade(_ id: String, correct: Bool, scope: String) {
        guard !keys([id]).isEmpty else { return }
        let value = UserDefaults.standard.dictionary(forKey: key(scope))
        var missed = Set(keys(value?["missed"]))
        var solved = Set(keys(value?["solved"]))
        if correct {
            missed.remove(id); solved.insert(id)
        } else {
            solved.remove(id); missed.insert(id)
        }
        UserDefaults.standard.set(["missed": missed.sorted(), "solved": solved.sorted(), "places": places(value?["places"])] as [String: Any], forKey: key(scope))
    }

    static func missed(_ scope: String) -> Int {
        keys(UserDefaults.standard.dictionary(forKey: key(scope))?["missed"]).count
    }
}

private struct OfflineStudyAtlas: UIViewRepresentable {
    let scope: String
    let light: Bool
    let uiStyle: StudyUIStyle
    let motionEnabled: Bool

    private var displayScript: String {
        // The inline atlas bootstrap runs before any terrain scripts or asynchronous messages.
        "window.studyAtlasDisplay = {tone:'\(light ? "day" : "night")',style:'\(uiStyle.rawValue)',motion:'\(motionEnabled ? "on" : "off")'};"
    }

    private var motionScript: String {
        "document.documentElement.dataset.motion = '\(motionEnabled ? "on" : "off")';"
    }
    let topic: Int?
    let review: Bool
    let question: Int?
    let revision: Int
    let onTimed: (Int) -> Void
    let onFailure: () -> Void
    let onRegion: (GeoCoordinate, Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(WKUserScript(
            source: displayScript, injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: "geoStudy")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsLinkPreview = false
        let scripts = ["geo-routes", "geo-relief", "geo-regional", "geo-vector", "geo-vector-0",
                       "geo-vector-1", "geo-vector-2", "world-natural", "geo_world_rivers_10m",
                       "geo-city-dem", "wave-climate", "world-atlas", "geo-city-data", "city-scene", "city-model"]
        guard let url = Bundle.main.url(forResource: "atlas", withExtension: "html", subdirectory: "Geo"),
              Bundle.main.url(forResource: "city-model", withExtension: "css", subdirectory: "Geo") != nil,
              scripts.allSatisfy({ Bundle.main.url(forResource: $0, withExtension: "js", subdirectory: "Geo") != nil }) else {
            DispatchQueue.main.async { onFailure() }
            return view
        }
        context.coordinator.file = url.standardizedFileURL
        view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let changed = context.coordinator.parent.light != light
        let styleChanged = context.coordinator.parent.uiStyle != uiStyle
        let motionChanged = context.coordinator.parent.motionEnabled != motionEnabled
        let refresh = context.coordinator.parent.revision != revision
        context.coordinator.parent = self
        if refresh {
            let data = UserDefaults.standard.dictionary(forKey: GeographyPractice.key(scope)) ?? [:]
            let answer: [String: Any] = ["places": GeographyPractice.places(data["places"]), "missed": GeographyPractice.keys(data["missed"]), "solved": GeographyPractice.keys(data["solved"])]
            if let bytes = try? JSONSerialization.data(withJSONObject: answer), let json = String(data: bytes,encoding:.utf8) {
                view.evaluateJavaScript("window.geoRestore?.(\(json))")
            }
        }
        // geoRestore 会重建练习。仅切换外观时保留答题进度、地图视角与缩放。
        if motionChanged || styleChanged || changed {
            let scripts = view.configuration.userContentController
            scripts.removeAllUserScripts()
            scripts.addUserScript(WKUserScript(source: displayScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if motionChanged { view.evaluateJavaScript(motionScript) }
        if styleChanged {
            view.evaluateJavaScript("document.documentElement.dataset.uiStyle = '\(uiStyle.rawValue)'")
        }
        if changed { view.evaluateJavaScript("window.geoSetLight?.(\(light ? "true" : "false"))") }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "geoStudy")
        view.stopLoading()
        view.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: OfflineStudyAtlas
        var file: URL?
        init(_ parent: OfflineStudyAtlas) { self.parent = parent }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            guard let file, let url, url.isFileURL, url.standardizedFileURL == file,
                  navigationAction.targetFrame?.isMainFrame == true else { decisionHandler(.cancel); return }
            decisionHandler(.allow)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { parent.onFailure() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { parent.onFailure() }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { parent.onFailure() }
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "geoStudy", message.frameInfo.isMainFrame,
                  let file, message.frameInfo.request.url?.standardizedFileURL == file,
                  let body = message.body as? [String: Any], let kind = body["type"] as? String else { return }
            let key = GeographyPractice.key(parent.scope)
            switch kind {
            case "geo-ready":
                let data = UserDefaults.standard.dictionary(forKey: key) ?? [:]
                var payload: [String: Any] = ["places": GeographyPractice.places(data["places"]), "missed": GeographyPractice.keys(data["missed"]),
                                             "solved": GeographyPractice.keys(data["solved"]),
                                             "light": parent.light, "uiStyle": parent.uiStyle.rawValue,
                                             "review": parent.review]
                if let topic = parent.topic, (0...8).contains(topic) { payload["topic"] = topic }
                if let question = parent.question, (0...2).contains(question) { payload["question"] = question }
                guard let bytes = try? JSONSerialization.data(withJSONObject: payload),
                      let json = String(data: bytes, encoding: .utf8) else { return }
                message.webView?.evaluateJavaScript(parent.motionScript + "window.geoRestore(\(json))")
            case "geo-drill":
                if let i = body["topic"] as? Int, (0...8).contains(i) { parent.onTimed(i) }
            case "geo-result":
                let item: [String: Any] = ["places": GeographyPractice.places(body["places"]), "missed": GeographyPractice.keys(body["missed"]), "solved": GeographyPractice.keys(body["solved"])]
                UserDefaults.standard.set(item, forKey: key)
            case "geo-region":
                guard let lon = body["lon"] as? Double, let lat = body["lat"] as? Double, let height = body["height"] as? Double,
                      (-180...180).contains(lon), (-90...90).contains(lat), (-12000...9000).contains(height) else { return }
                parent.onRegion(GeoCoordinate(lat: lat, lon: lon), height)
            case "geo-failed": parent.onFailure()
            default: break
            }
        }
    }
}
