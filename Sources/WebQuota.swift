import SwiftUI
import WebKit

@MainActor final class WebQuota: NSObject, ObservableObject, WKNavigationDelegate {
    let view: WKWebView
    static let page = URL(string:"https://chatgpt.com/settings/usage")!
    private var probe: Timer?
    private var epoch = 0
    private var attempts = 0
    private var loading = false
    var onResult: (([Meter],String?) -> Void)?
    static func key(_ p:Profile) -> String { "codex.page." + p.id }
    enum Stage: String {
        case waiting = "等待登录", signing = "登录中", reading = "正在读取额度", ready = "已读取额度", expired = "需要重新登录", failed = "暂时无法读取"
    }
    @Published private(set) var stage = Stage.waiting
    @Published private(set) var hint = ""
    @Published private(set) var events = [String]()
    @Published private(set) var host = "chatgpt.com"
    private var timeout: Timer?
    private var inLogin = false
    private var verified = false
    private var activeNavigation: WKNavigation?
    private let profile: Profile
    private func log(_ event:String) {
        events = Array((events + [Date().formatted(date:.omitted,time:.standard) + " " + event]).suffix(12))
    }
    static func enabled(_ p: Profile) -> Bool {
        configured(p) && UserDefaults.standard.bool(forKey:key(p)+".verified")
    }
    static func configured(_ p:Profile) -> Bool { p.vendor == .codex && UserDefaults.standard.string(forKey:key(p)) != nil }
    init(_ p:Profile) {
        profile = p
        verified = Self.enabled(p)
        let config = WKWebViewConfiguration()
        let k = Self.key(p)
        let uuid = UserDefaults.standard.string(forKey:k).flatMap { UUID(uuidString:$0) } ?? UUID()
        UserDefaults.standard.set(uuid.uuidString,forKey:k)
        if #available(iOS 17.0, *) { config.websiteDataStore = WKWebsiteDataStore(forIdentifier:uuid) }
        else { config.websiteDataStore = .nonPersistent() }
        view = WKWebView(frame:.zero,configuration:config)
        super.init(); view.navigationDelegate = self; view.allowsBackForwardNavigationGestures = true
    }
    private func cancelPending() {
        epoch += 1; probe?.invalidate(); timeout?.invalidate(); loading = false
    }
    private func armTimeout() {
        timeout?.invalidate()
        let ticket = epoch
        timeout = Timer.scheduledTimer(withTimeInterval:18,repeats:false) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, ticket == self.epoch else { return }
                self.log("等待超时")
                self.hint = "若页面空白，点重试或返回登录页；也可尝试官网提供的其他登录方式。"
                if self.loading { self.loading = false }
            }
        }
    }
    func refresh(manual:Bool = false) {
        guard manual || (!loading && !inLogin) else { return }
        cancelPending(); activeNavigation = nil
        if manual { view.stopLoading(); redirected = false }
        inLogin = false; loading = true; stage = .reading; hint = ""; log("请求用量页"); armTimeout()
        activeNavigation = view.load(URLRequest(url:Self.page,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:30))
    }
    func resumeLogin() {
        if inLogin && view.url != nil && stage != .failed { return }
        refresh(manual:true)
    }
    func recover(_ action:Int) {
        cancelPending(); activeNavigation = nil; view.stopLoading(); hint = ""; redirected = false
        loading = true; armTimeout()
        if action == 0 && view.canGoBack { log("返回"); activeNavigation = view.goBack() }
        else if action == 1, let url = view.url, Self.allowed(url) {
            log("重载"); activeNavigation = view.reload()
        } else {
            log("重新登录"); inLogin = true; stage = .waiting
            activeNavigation = view.load(URLRequest(url:URL(string:"https://chatgpt.com/auth/login")!))
        }
    }
    private static func allowed(_ u:URL) -> Bool {
        guard u.scheme == "https", u.port == nil || u.port == 443, u.user == nil, u.password == nil, let h = u.host?.lowercased() else { return false }
        return ["chatgpt.com","auth.openai.com","accounts.google.com","appleid.apple.com","account.apple.com","login.live.com","login.microsoftonline.com"].contains(h)
    }
    private func failure(_ message:String) {
        cancelPending(); stage = .failed; hint = message; log(message); onResult?([],message)
    }
    func suspendForSafari() {
        cancelPending(); onResult = nil; view.navigationDelegate = nil; view.stopLoading()
    }
    func disconnect() {
        cancelPending(); UserDefaults.standard.removeObject(forKey:Self.key(profile)+".verified"); onResult = nil; view.navigationDelegate = nil; view.stopLoading()
        view.configuration.websiteDataStore.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {}
    }
    func webView(_ webView:WKWebView, didStartProvisionalNavigation navigation:WKNavigation!) {
        cancelPending(); activeNavigation = navigation; loading = true; log("开始导航"); armTimeout()
    }
    private var returning = false
    private var redirected = false
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        if action.targetFrame?.isMainFrame != false {
            if action.request.url?.host?.lowercased() == "accounts.google.com" {
                activeNavigation = nil; inLogin = true
                failure("Google 登录请关闭此页，选择 Safari 同步")
                decisionHandler(.cancel); return
            }
            guard let u = action.request.url, Self.allowed(u), let h = u.host else {
                failure("已阻止未授权跳转，请返回登录页"); decisionHandler(.cancel); return
            }
            host = h; log("导航 · " + h)
            if h != "chatgpt.com" || u.path.hasPrefix("/auth/") {
                returning = true; inLogin = true
                stage = h == "chatgpt.com" ? (verified ? .expired : .waiting) : .signing
                hint = h == "accounts.google.com" ? "Google 页面若空白，请点下方重试或返回登录页。" : ""
                if verified { verified = false; UserDefaults.standard.removeObject(forKey:Self.key(profile)+".verified") }
                onResult?([],stage.rawValue)
            }
            if action.targetFrame == nil {
                decisionHandler(.cancel)
                guard action.request.httpMethod == "GET" else { failure("不支持该登录弹窗，请换用其他登录方式"); return }
                log("同窗打开"); activeNavigation = webView.load(action.request); return
            }
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView, didFinish navigation:WKNavigation!) {
        guard navigation === activeNavigation else { return }
        timeout?.invalidate(); loading = false; attempts = 0; log("页面完成 · " + host)
        if returning, !redirected, let u = webView.url, u.host == "chatgpt.com", u.path.isEmpty || u.path == "/" {
            redirected = true; refreshAfterLogin(); return
        }
        inspect()
    }
    private func refreshAfterLogin() { inLogin = false; returning = false; refresh() }
    func webView(_ webView:WKWebView, didFail navigation:WKNavigation!, withError error:Error) { fail(navigation,error) }
    func webView(_ webView:WKWebView, didFailProvisionalNavigation navigation:WKNavigation!, withError error:Error) { fail(navigation,error) }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { failure("网页进程已退出，请重试") }
    private func fail(_ navigation:WKNavigation?,_ e:Error) {
        guard navigation === activeNavigation else { return }
        let code = (e as NSError).code
        if code == NSURLErrorCancelled { loading = false; log("导航取消"); return }
        failure("页面加载失败（\(code)），请重试")
    }
    func inspect() {
        probe?.invalidate()
        guard let url = view.url, Self.allowed(url), url.host == "chatgpt.com", ["/codex/settings/usage","/codex/cloud/settings/analytics","/settings/usage"].contains(url.path) else {
            inLogin = true
            if stage == .reading { stage = .waiting; onResult?([],stage.rawValue) }
            armTimeout(); return
        }
        inLogin = false; returning = false; redirected = false; hint = ""
        if attempts == 0 { stage = .reading; log("解析用量区块") }
        guard let path = Bundle.main.url(forResource:"QuotaPage",withExtension:"txt"), let js = try? String(contentsOf:path,encoding:.utf8) else { failure("缺少解析资源"); return }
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
            if !meters.isEmpty {
                if self.stage != .ready { self.log("额度验证通过") }
                self.verified = true; self.stage = .ready
                UserDefaults.standard.set(true,forKey:Self.key(self.profile)+".verified")
                self.onResult?(meters,nil)
            }
            if meters.count == 2 || (meters.count == 1 && self.attempts >= 4) { return }
            if self.attempts >= 15 { self.failure("未识别额度，请检查登录和用量页"); return }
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
struct LoginScreen: View {
    @ObservedObject var client: WebQuota
    @Environment(\.dismiss) var dismiss
    @State private var diagnostics = false
    var body: some View {
        NavigationStack {
            VStack(spacing:6) {
                Text(client.host + " · " + client.stage.rawValue).font(.caption).foregroundColor(.secondary)
                if !client.hint.isEmpty { Text(client.hint).font(.caption).foregroundColor(.orange).padding(.horizontal) }
                SiteView(client:client)
                HStack {
                    Button("后退") { client.recover(0) }; Spacer()
                    Button("重试") { client.recover(1) }; Spacer()
                    Button("返回登录页") { client.recover(2) }; Spacer()
                    Button("诊断") { diagnostics = true }
                }.font(.subheadline).padding(.horizontal).frame(minHeight:44)
            }.navigationTitle("ChatGPT 官网").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.navigationBarLeading) { Button("用量页") { client.refresh(manual:true) } }
                ToolbarItem(placement:.navigationBarTrailing) { Button("完成") { dismiss() } }
            }
            .alert("最近登录阶段",isPresented:$diagnostics) {
                Button("关闭",role:.cancel) {}
            } message: { Text(client.events.joined(separator:"\n")) }
        }
    }
}
struct CodexConnect: View {
    let v: Profile
    @ObservedObject var board: Board
    @State private var present = false
    @State private var confirm = false
    var body: some View {
        Section("其他方式 · App 内登录") {
            Button(WebQuota.enabled(v) ? "打开官方用量页" : (WebQuota.configured(v) ? "继续 App 内登录" : "使用非 Google 方式登录")) { board.openPage(v,interactive:true); present = true }
            Text("仅识别官网显示的 5 小时和每周额度。登录由网站处理；Google 登录请用上方 Safari 入口。iOS 16 重启应用后需重新登录。") .font(.caption)
            if WebQuota.configured(v) {
                if let e = board.errors[v] { Text(e).foregroundColor(.orange) }
                Button("断开并清除本机网页会话",role:.destructive) { confirm = true }
            }
        }.confirmationDialog("清除本账号本机网页会话并恢复原数据源？",isPresented:$confirm) {
            Button("断开",role:.destructive) { board.disconnect(v); Task { await board.refresh() } }
        }.sheet(isPresented:$present) {
            if let c = board.clients[v] { LoginScreen(client:c) }
        }
    }
}
