import SwiftUI
import WebKit

/// 只用于「六科提高」与「知识网格」两块独立 HTML，加载 Bundle 内的静态文件。
/// 不是整站壳：其余 13 页全部原生。
///
/// 注意（P4 要补）：
/// - `file://` 下页面里的 `/api/*` 请求不可用；知识网格需要注入 `window.__FX_DATA__`
///   并覆盖 `window.fetch`，写操作经 `WKScriptMessageHandler` 回到原生。完整脚本见
///   `07-六科提高与知识网格-内嵌评估.md` 第 4 节。
struct EmbeddedWebView: UIViewRepresentable {
    let subdirectory: String
    let resource: String

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        load(in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    private func load(in webView: WKWebView) {
        guard let url = Bundle.main.url(forResource: resource,
                                        withExtension: "html",
                                        subdirectory: subdirectory) else {
            let message = """
            <html><body style="font-family:-apple-system;padding:24px">
            <h3>缺少资源</h3>
            <p>Bundle 内没有 <code>\(subdirectory)/\(resource).html</code>。</p>
            <p>请按 <code>Resources/README.txt</code> 从 Windows 主站复制静态文件后重新构建。</p>
            </body></html>
            """
            webView.loadHTMLString(message, baseURL: nil)
            return
        }
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }
}

/// 六科提高：六个独立 HTML 共用一套 boost-core。
/// 资源文件名统一用 ASCII，避免 zip / 自签工具按 GBK 解码中文名导致 Bundle 里找不到文件。
struct BoostPage: View {
    private struct Subject: Identifiable {
        let name: String
        let file: String
        var id: String { name }
    }

    private let subjects: [Subject] = [
        Subject(name: "语文", file: "yuwen"),
        Subject(name: "数学", file: "shuxue"),
        Subject(name: "英语", file: "yingyu"),
        Subject(name: "物理", file: "wuli"),
        Subject(name: "化学", file: "huaxue"),
        Subject(name: "地理", file: "dili")
    ]

    @State private var subject = "语文"

    var body: some View {
        VStack(spacing: 0) {
            Picker("学科", selection: $subject) {
                ForEach(subjects) { item in
                    Text(item.name).tag(item.name)
                }
            }
            .pickerStyle(.segmented)
            .padding(DS.Spacing.md)

            EmbeddedWebView(subdirectory: "Boost", resource: file(for: subject))
                .id(subject)
        }
        .background(LSBackground())
        .navigationTitle("六科提高")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func file(for name: String) -> String {
        subjects.first { $0.name == name }?.file ?? "index"
    }
}

/// 知识网格：mindmap.html + mindmap-kb.js + mindmap-details.js。
struct MindmapPage: View {
    var body: some View {
        EmbeddedWebView(subdirectory: "Mindmap", resource: "mindmap")
            .background(LSBackground())
            .navigationTitle("知识网格")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
    }
}
