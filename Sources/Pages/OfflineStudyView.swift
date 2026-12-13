import SwiftUI
import WebKit

struct StudyReaderInput {
    let name: String
    let content: String
}

struct LessonDirectory: View {
    var body: some View {
        StudyResourceView(reader:false,inputs:[])
            .navigationTitle("微课与公式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.primaryAction) {
                    Menu("更多") {
                        NavigationLink("互动课堂") { TodayNextLessonView() }
                        NavigationLink("公式卡与单位校验") { FormulaCardPage() }
                    }
                }
            }
    }
}

struct OfflineStudyView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    var reader = false
    var inputs: [StudyReaderInput] = []
    var body: some View {
        NavigationStack {
            Group {
                if reader {
                    StudyResourceView(reader:true,inputs:inputs).navigationTitle("对照阅读")
                } else { LessonDirectory() }
            }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("关闭") { dismiss() } } }
        }
        .onChange(of:store.spaceID) { _, _ in dismiss() }
    }
}

private struct StudyResourceView: UIViewRepresentable {
    let reader: Bool
    let inputs: [StudyReaderInput]
    @Environment(\.colorScheme) private var scheme
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame:.zero,configuration:config)
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        web.navigationDelegate = context.coordinator
        func read(_ name: String, _ ext: String) -> String? {
            guard let url = Bundle.main.url(forResource:name,withExtension:ext,subdirectory:"StudyFlow") else { return nil }
            return try? String(contentsOf:url,encoding:.utf8)
        }
        let key = reader ? "reader" : "lessons"
        guard let base = read("study-kit","css"), let js = read("study-" + key,"js") else {
            web.loadHTMLString("<p>未能加载离线资源，请检查应用版本。</p>",baseURL:nil)
            return web
        }
        let extra = reader ? read("study-reader","css") ?? "" : ""
        let tone = scheme == .dark ? "night" : "day"
        web.loadHTMLString("""
        <!doctype html><html lang="zh-CN" data-study-tone="\(tone)"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: blob:; frame-src blob:; script-src 'unsafe-inline'; style-src 'unsafe-inline'; object-src 'none'">
        <style>body{margin:0} \(base) \(extra)</style></head><body>
        <script>window.studyMobile='\(key)';\(js)</script></body></html>
        """,baseURL:nil)
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        let tone = scheme == .dark ? "night" : "day"
        web.evaluateJavaScript("document.documentElement.dataset.studyTone='\(tone)'")
    }
    func makeCoordinator() -> Coordinator { Coordinator(inputs) }
    final class Coordinator: NSObject, WKNavigationDelegate {
        private var inputs: [StudyReaderInput]
        init(_ inputs: [StudyReaderInput]) { self.inputs = inputs }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !inputs.isEmpty else { return }
            let files = inputs.map { ["name":$0.name,"content":$0.content] }
            inputs = []
            webView.callAsyncJavaScript("""
            const docs = files.map(f => new File([Uint8Array.from(atob(f.content), c=>c.charCodeAt(0))],f.name));
            await window.openReader(docs);
            """, arguments:["files":files], in:nil, in:.page) { [weak webView] result in
                if case .failure = result {
                    webView?.evaluateJavaScript("document.getElementById('bkStatus').textContent='云盘文件未能打开，请下载后选择本地文件。'")
                }
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            let safe = url?.absoluteString == "about:blank" ||
                (navigationAction.targetFrame?.isMainFrame == false && url?.scheme == "blob")
            decisionHandler(safe ? .allow : .cancel)
        }
    }
}
