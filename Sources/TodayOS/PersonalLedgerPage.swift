import CryptoKit
import SwiftUI
import WebKit

struct PersonalLedgerPage: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    var quick = false

    var body: some View {
        PrivacyGate {
            LedgerSurface(store: store, quick: quick)
                .id(store.spaceID)
                .background(DS.Palette.canvas)
        }
        .navigationTitle("记账本")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if quick { Button("完成") { dismiss() } }
                else {
                    Menu {
                        Button("如何绑定操作按钮", systemImage: "button.programmable") { showHelp = true }
                    } label: { Label("记账帮助", systemImage: "questionmark.circle") }
                }
            }
        }
        .alert("操作按钮快速记账", isPresented: $showHelp) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("在「快捷指令」新建快捷指令，添加 Today OS 的「快速记账」操作。再到「设置 → 操作按钮 → 快捷指令」选中它。")
        }
    }

    @State private var showHelp = false
}

private struct LedgerSurface: UIViewRepresentable {
    let store: LocalStore
    let quick: Bool

    func makeCoordinator() -> LocalBook { LocalBook(store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "personalLedger")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.navigationDelegate = context.coordinator
        guard let file = Bundle.main.url(forResource: "personal-ledger", withExtension: "html", subdirectory: "StudyFlow"),
              let url = URL(string: file.absoluteString + (quick ? "#quick" : "")) else {
            web.loadHTMLString("<p>账本资源缺失，请重新安装完整版本。</p>", baseURL: nil)
            return web
        }
        web.loadFileURL(url, allowingReadAccessTo: file)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: LocalBook) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "personalLedger", contentWorld: .page)
        view.stopLoading()
    }

    // 账本只存在本机，独立于学习存档、云同步、积分及 API 费用。
    @MainActor
    final class LocalBook: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
        private let store: LocalStore
        private let owner: String
        private let file: URL
        private var original: Data?

        init(store: LocalStore) {
            let space = store.spaceID
            self.store = store
            owner = space
            let token = SHA256.hash(data: Data(space.utf8)).map { String(format: "%02x", $0) }.joined()
            file = URL.applicationSupportDirectory.appendingPathComponent("ledger-v1-\(token).json")
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            let allowed = url?.isFileURL == true && url?.lastPathComponent == "personal-ledger.html"
            decisionHandler(allowed || url?.absoluteString == "about:blank" ? .allow : .cancel)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
                  message.frameInfo.request.url?.lastPathComponent == "personal-ledger.html",
                  store.spaceID == owner, let body = message.body as? [String: String] else {
                replyHandler(nil, "请重新打开当前账号的记账本。")
                return
            }
            do {
                let fm = FileManager.default
                let current = fm.fileExists(atPath: file.path) ? try Data(contentsOf: file) : Data()
                switch body["op"] {
                case "load":
                    guard let text = String(data: current, encoding: .utf8) else {
                        replyHandler(nil, "账本格式异常，已保留原文件。")
                        return
                    }
                    original = current
                    replyHandler(text, nil)
                case "save":
                    guard original == current, let raw = body["data"], !raw.isEmpty else {
                        replyHandler(nil, "账本有新变动，请关闭后重新打开。")
                        return
                    }
                    let data = Data(raw.utf8)
                    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: file, options: [.atomic, .completeFileProtection])
                    original = data
                    replyHandler(true, nil)
                default:
                    replyHandler(nil, "请更新记账本。")
                }
            } catch {
                replyHandler(nil, "无法读写账本，请检查设备解锁状态和可用空间。")
            }
        }
    }
}
