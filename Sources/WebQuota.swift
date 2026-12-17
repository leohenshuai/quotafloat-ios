import SwiftUI
import WebKit

@MainActor final class WebQuota: NSObject, WKNavigationDelegate {
    let view: WKWebView
    static let page = URL(string:"https://chatgpt.com/settings/usage")!
    private var probe: Timer?
    private var epoch = 0
    private var attempts = 0
    private var loading = false
    var onResult: (([Meter],String?) -> Void)?
    static func key(_ p:Profile) -> String { "codex.page." + p.id }
    static func enabled(_ p:Profile) -> Bool { p.vendor == .codex && UserDefaults.standard.string(forKey:key(p)) != nil }
    init(_ p:Profile) {
        let config = WKWebViewConfiguration()
        let k = Self.key(p)
        let uuid = UserDefaults.standard.string(forKey:k).flatMap { UUID(uuidString:$0) } ?? UUID()
        UserDefaults.standard.set(uuid.uuidString,forKey:k)
        if #available(iOS 17.0, *) { config.websiteDataStore = WKWebsiteDataStore(forIdentifier:uuid) }
        else { config.websiteDataStore = .nonPersistent() }
        view = WKWebView(frame:.zero,configuration:config)
        super.init(); view.navigationDelegate = self
    }
    func refresh() {
        guard !loading else { return }
        loading = true; probe?.invalidate()
        view.load(URLRequest(url:Self.page,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:30))
    }
    func disconnect() {
        epoch += 1; probe?.invalidate(); onResult = nil; view.navigationDelegate = nil; view.stopLoading()
        view.configuration.websiteDataStore.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {}
    }
    func webView(_ webView:WKWebView, didStartProvisionalNavigation navigation:WKNavigation!) {
        epoch += 1; probe?.invalidate(); loading = true
    }
    private var returning = false
    private var redirected = false
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        if action.targetFrame?.isMainFrame != false {
            guard let u = action.request.url, u.scheme == "https", let host = u.host, ["chatgpt.com","auth.openai.com","accounts.google.com","appleid.apple.com","account.apple.com","login.live.com","login.microsoftonline.com"].contains(host), u.port == nil || u.port == 443 else {
                loading = false; onResult?([],"未允许的登录跳转，请返回官网"); decisionHandler(.cancel); return
            }
            if u.path.hasPrefix("/auth/login") || host == "auth.openai.com" { returning = true }
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView, didFinish navigation:WKNavigation!) {
        loading = false; attempts = 0
        if returning, !redirected, let u = webView.url, u.host == "chatgpt.com", u.path.isEmpty || u.path == "/" {
            redirected = true; refresh(); return
        }
        inspect()
    }
    func webView(_ webView:WKWebView, didFail navigation:WKNavigation!, withError error:Error) { fail(error) }
    func webView(_ webView:WKWebView, didFailProvisionalNavigation navigation:WKNavigation!, withError error:Error) { fail(error) }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { loading = false; probe?.invalidate(); onResult?([],"页面已暂停，请刷新") }
    private func fail(_ e:Error) {
        if (e as NSError).code == NSURLErrorCancelled { return }
        loading = false; probe?.invalidate(); onResult?([],"官网加载失败，请重试")
    }
    func inspect() {
        probe?.invalidate()
        guard let url = view.url, url.scheme == "https", url.host == "chatgpt.com", (url.path.hasPrefix("/codex/") || url.path == "/settings/usage" || url.path == "/settings/usage/") else { onResult?([],"请在官网完成登录，再点用量页"); return }
        guard let path = Bundle.main.url(forResource:"QuotaPage",withExtension:"txt"), let js = try? String(contentsOf:path,encoding:.utf8) else { onResult?([],"缺少解析资源"); return }
        let generation = epoch
        view.evaluateJavaScript(js,in:nil,in:.defaultClient) { [weak self] result in
            guard let self = self, self.epoch == generation else { return }
            var meters = [Meter]()
            if case .success(let value) = result, let rows = value as? [[String:Any]] {
                for row in rows {
                    guard let n = row["minutes"] as? Int, [300,10080].contains(n), let p = row["left"] as? Int, (0...100).contains(p) else { continue }
                    let reset = (row["reset"] as? NSNumber).map { Date(timeIntervalSince1970:$0.doubleValue) }
                    meters.append(Meter(label:n == 300 ? "5h" : "7天",text:"\(p)%",percent:p,reset:reset))
                }
            }
            self.attempts += 1
            if !meters.isEmpty { self.onResult?(meters,nil) }
            if meters.count == 2 || (meters.count == 1 && self.attempts >= 4) { return }
            if self.attempts >= 15 { self.onResult?([],"未识别额度，请检查登录和用量页"); return }
            self.probe = Timer.scheduledTimer(withTimeInterval:2,repeats:false) { [weak self] _ in
                Task { @MainActor in self?.inspect() }
            }
        }
    }
}
struct SiteView: UIViewRepresentable {
    let client: WebQuota
    func makeUIView(context:Context) -> WKWebView { client.view }
    func updateUIView(_ uiView:WKWebView,context:Context) {}
}
struct CodexConnect: View {
    let v: Profile
    @ObservedObject var board: Board
    @State private var present = false
    @State private var confirm = false
    var body: some View {
        Section("ChatGPT · 自动识别") {
            Button(WebQuota.enabled(v) ? "打开官方用量页" : "登录 ChatGPT 并读取额度") { board.openPage(v); present = true }
            Text("仅识别官网显示的 5 小时和每周额度。登录由网站处理；若官网拒绝内嵌登录，请使用电脑同步。iOS 16 重启应用后需重新登录。") .font(.caption)
            if WebQuota.enabled(v) {
                if let e = board.errors[v] { Text(e).foregroundColor(.orange) }
                Button("断开并清除本机网页会话",role:.destructive) { confirm = true }
            }
        }.confirmationDialog("清除本账号本机网页会话并恢复原数据源？",isPresented:$confirm) {
            Button("断开",role:.destructive) { board.disconnect(v); Task { await board.refresh() } }
        }.sheet(isPresented:$present) {
            NavigationStack {
                if let c = board.clients[v] {
                    VStack {
                        Text(board.errors[v] ?? board.rows[v]?.map(\.line).joined(separator:" · ") ?? "正在读取官网…").font(.caption)
                        SiteView(client:c)
                    }.navigationTitle("ChatGPT 官网").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement:.navigationBarLeading) { Button("用量页") { c.refresh() } }
                        ToolbarItem(placement:.navigationBarTrailing) { Button("完成") { present = false } }
                    }
                }
            }
        }
    }
}
