import SwiftUI

@MainActor final class Board: ObservableObject {
    @Published var rows = [Profile:[Meter]]()
    @Published var errors = [Profile:String]()
    @Published var notice = ""
    @Published var busy = false
    let panel = FloatPanel()
    @Published var options = Options.read() { didSet { options.save(); rebuild() } }
    func add(_ vendor: Vendor) -> Profile {
        var n = 2
        while options.accounts.contains(where:{ $0.title == vendor.id + " · " + String(n) }) { n += 1 }
        let p = Profile(id:UUID().uuidString,vendor:vendor,title:vendor.id + " · " + String(n))
        options.accounts.append(p); return p
    }
    private var cooldown = [Profile:Date]()
    private var invalid = Set<Profile>()
    @Published var snapshots = [Profile:Snapshot]()
    func loadSnapshot(_ v: Profile) {
        feeds[v] = nil; let s = Snapshot.read(v)
        snapshots[v] = s; rows[v] = s?.meters; dates[v] = s?.date; errors[v] = nil
        rebuild()
    }
    @Published var feeds = [Profile:Feed]()
    func apply(_ f: Feed,to v: Profile) {
        snapshots[v] = nil; feeds[v] = f; dates[v] = f.date
        let ms = f.meters
        rows[v] = ms
        errors[v] = f.date.timeIntervalSinceNow < -1800 || ms.isEmpty ? "同步数据过期 · 请更新电脑端" : nil
    }
    @Published var clients = [Profile:WebQuota]()
    func openPage(_ v: Profile,interactive:Bool = false) {
        if let c = clients[v] { if interactive { c.resumeLogin() } else { c.refresh() }; return }
        clear(v)
        let client = WebQuota(v)
        clients[v] = client
        errors[v] = "正在读取官网…"
        client.onResult = { [weak self, weak client] meters,error in
            guard let self = self, let client = client, self.clients[v] === client else { return }
            self.errors[v] = error
            self.rows[v] = error == nil ? meters : nil
            self.dates[v] = error == nil ? Date() : nil
            self.rebuild()
        }
        client.refresh()
    }
    func disconnect(_ v: Profile) {
        if WebQuota.configured(v) {
            let c = clients.removeValue(forKey:v) ?? WebQuota(v)
            c.disconnect(); UserDefaults.standard.removeObject(forKey:WebQuota.key(v)); clear(v)
        }
    }
    func readSafari(_ v:Profile) {
        rows[v] = nil; dates[v] = nil
        guard let b = SafariBridge.binding, b.id.uuidString == UserDefaults.standard.string(forKey:"quota.safari.session") else { errors[v] = "请检查 Safari 共享权限"; return }
        guard let f = SafariBridge.report, f.id == b.id else { errors[v] = "等待 Safari 用量页同步"; return }
        let date = Date(timeIntervalSince1970:Double(f.captured))
        let values = f.windows.filter { $0.valid(Int(Date().timeIntervalSince1970)) }.sorted { $0.minutes < $1.minutes }
        guard (-1800...60).contains(date.timeIntervalSinceNow), !values.isEmpty else { errors[v] = "数据过期，请在 Safari 刷新用量页"; return }
        rows[v] = values.map { w in
            Meter(label:w.minutes == 300 ? "5h" : "7天",text:"\(w.left)%",percent:w.left,reset:w.reset.map { Date(timeIntervalSince1970:Double($0)) })
        }
        dates[v] = date; errors[v] = nil
    }
    func tick() {
        for v in options.accounts where BrowserSource.active(v) { readSafari(v) }
        for v in clients.keys {
            if let date = dates[v], Date().timeIntervalSince(date) >= Double(options.minutes*60+90) || rows[v]?.contains(where: { ($0.reset ?? .distantFuture) <= Date() }) == true { errors[v] = "额度待重新读取" }
        }
        for (v,f) in Array(feeds) { apply(f,to:v) }; rebuild()
    }
    private var dates = [Profile:Date]()
    private var last = Date.distantPast
    init() { panel.report = { [weak self] in self?.notice = $0 } }
    func refresh(force: Bool = true) async {
        guard !busy, force || Date().timeIntervalSince(last) >= Double(options.minutes * 60) else { return }
        last = Date(); busy = true; defer { busy = false }
        for v in options.accounts {
            if BrowserSource.active(v) { readSafari(v); continue }
            if WebQuota.enabled(v) { openPage(v); continue }
            if clients[v] != nil { continue }
            if v.vendor == .codex || v.vendor == .claude {
                if let bookmark = Feed.saved(v) {
                    do { let f = try await Task.detached { try Feed.read(v,bookmark:bookmark) }.value; apply(f,to:v) }
                    catch { feeds[v] = nil; errors[v] = "同步文件不可读 · 请检查授权或下载" }
                } else { loadSnapshot(v) }
                continue
            }
            snapshots[v] = nil
            if invalid.contains(v) || (cooldown[v] ?? .distantPast) > Date() { continue }
            guard let a = Vault.read(v) else { rows[v] = nil; errors[v] = nil; continue }
            guard let url = URL(string:a.url), url.scheme == "https", url.host != nil, v.vendor == .custom || a.url == v.endpoint else { errors[v] = "地址无效"; continue }
            var request = URLRequest(url:url,timeoutInterval:15)
            request.setValue("Bearer " + a.token, forHTTPHeaderField:"Authorization")
            let config = URLSessionConfiguration.ephemeral; config.httpShouldSetCookies = false; config.urlCache = nil
            let session = URLSession(configuration:config,delegate:Direct(),delegateQueue:nil)
            defer { session.invalidateAndCancel() }
            do {
                let (bytes,response) = try await session.bytes(for:request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else {
                    if [401,403].contains(status) { invalid.insert(v); errors[v] = "授权失效或权限不足 · 请重新配置" }
                    else if status == 429 {
                        let wait = Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 600
                        cooldown[v] = Date().addingTimeInterval(max(300,min(86400,wait)))
                        errors[v] = "触发限流 · 已暂停重试"
                    } else { errors[v] = "HTTP \(status)" }
                    continue
                }
                var data = Data()
                for try await byte in bytes { if data.count >= 524288 { throw URLError(.dataLengthExceedsMaximum) }; data.append(byte) }
                guard let json = (try? JSONSerialization.jsonObject(with:data)) as? Object else { errors[v] = "非 JSON 响应"; continue }
                let values = v.vendor.parse(json,path:a.path)
                guard !values.isEmpty else { errors[v] = "未识别余额字段"; continue }
                rows[v] = values; dates[v] = Date(); errors[v] = nil
            } catch { errors[v] = "网络或响应异常" }
        }
        rebuild()
    }
    func clear(_ v: Profile) { feeds[v] = nil; invalid.remove(v); cooldown[v] = nil; snapshots[v] = nil; rows[v] = nil; dates[v] = nil; errors[v] = nil; rebuild() }
    func rebuild() {
        var pages = [[String]]()
        var bars = [[Int?]]()
        for v in options.accounts {
            guard v.visible, options.fixed.isEmpty || options.fixed == v.id else { continue }
            if let e = errors[v] { pages.append([v.title,e]); bars.append([]); continue }
            guard let data = rows[v], let date = dates[v] else { continue }
            let stamp = (BrowserSource.active(v) ? "Safari " : "") + (feeds[v] != nil ? "同步 " : (snapshots[v] == nil ? "" : "快照 ")) + date.formatted(.dateTime.month().day().hour().minute())
            for i in stride(from:0,to:data.count,by:2) {
                let items = data.dropFirst(i).prefix(2)
                pages.append([v.title+"   剩余 · "+stamp]+items.map { options.line($0) })
                bars.append(items.map(\.percent))
            }
        }
        panel.options = options
        panel.percentages = bars
        panel.pages = pages.isEmpty ? [["余量窗  /  QUOTA", "请配置或选择可见账号"]] : pages
    }
}
@main struct QuotaApp: App {
    @StateObject private var board = Board()
    @State private var prefs = false
    @State private var selected: Profile?
    @Environment(\.scenePhase) var phase
    let clock = Timer.publish(every:60,on:.main,in:.common).autoconnect()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                VStack {
                    Preview(panel:board.panel).aspectRatio(2.4,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:20)).padding(.horizontal)
                    Button { board.panel.start() } label: { Label("开启画中画",systemImage:"pip.enter").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).padding(.horizontal)
                    if !board.notice.isEmpty { Text(board.notice).font(.caption) }
                    List {
                        Section("平台 · 点击配置") {
                            ForEach(board.options.accounts) { v in
                                Button { selected = v } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        HStack { Text(v.title).bold(); Spacer(); Image(systemName:"chevron.right").font(.caption) }
                                        if let e = board.errors[v] { Text(e).foregroundColor(.orange) }
                                        else if let ms = board.rows[v] {
                                            if let f = board.feeds[v] { Text("电脑同步 · " + f.date.formatted()).font(.caption) }
                                            if let s = board.snapshots[v] { Text("本地快照 · " + s.date.formatted()).font(.caption).foregroundColor(.orange) }
                                            ForEach(ms) { m in
                                                Text(board.options.line(m)).font(.subheadline.monospacedDigit())
                                                if let p = m.percent { ProgressView(value:Double(p),total:100).tint(p <= board.options.threshold ? Color.orange : Color(uiColor:board.options.accent)) }
                                            }
                                        } else { Text(board.busy ? "检查中" : "未读取").foregroundColor(.secondary).font(.caption) }
                                    }
                                }.buttonStyle(.plain).disabled(board.busy)
                            }
                        }
                        Menu {
                            ForEach(Vendor.allCases) { vendor in
                                Button(vendor.id) { selected = board.add(vendor) }
                            }
                        } label: { Label("添加账号",systemImage:"plus.circle") }.disabled(board.busy)
                        Text("每 \(board.options.minutes) 分钟查询 · \(board.options.fixed.isEmpty ? String(board.options.interval) + " 秒轮换" : "固定账号")。后台可能暂停，快照不会自动更新。") .font(.footnote).foregroundColor(.secondary)
                    }
                }.navigationTitle("余量窗").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.navigationBarLeading) { Button { prefs = true } label: { Image(systemName:"slider.horizontal.3") } }
                    ToolbarItem(placement:.navigationBarTrailing) { Button { Task { await board.refresh() } } label: { if board.busy { ProgressView() } else { Image(systemName:"arrow.clockwise") } }.disabled(board.busy) }
                }
                .sheet(isPresented:$prefs) { Preferences(board:board) }
                .sheet(item:$selected) { v in Editor(v:v,board:board) }
                .task { await board.refresh(force:false) }
                .onReceive(clock) { _ in board.tick(); if selected == nil && !prefs { Task { await board.refresh(force:false) } } }
                .onChange(of:phase) { p in if p == .active { board.tick() }; if p == .active && selected == nil && !prefs { Task { await board.refresh(force:false) } } }
            }.tint(.mint).preferredColorScheme(.dark)
        }
    }
}

struct Editor: View {
    let v: Profile
    @ObservedObject var board: Board
    @Environment(\.dismiss) var dismiss
    @State private var alias = ""
    @State private var token = ""
    @State private var account = ""
    @State private var url = ""
    @State private var path = "data.balance"
    @State private var error = ""
    @State private var remove = false
    var body: some View {
        NavigationStack {
            Form {
                Section(v.vendor.id) {
                    TextField("显示名",text:$alias)
                    Button("保存名称") {
                        let name = String(alias.trimmingCharacters(in:.whitespacesAndNewlines).prefix(20))
                        guard let i = board.options.accounts.firstIndex(of:v), !name.isEmpty else { return }
                        board.options.accounts[i].title = name; dismiss()
                    }.disabled(alias.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                if v.vendor == .codex || v.vendor == .claude {
                    if v.vendor == .codex {
                        SafariConnect(v:v,board:board)
                        if !BrowserSource.active(v) { CodexConnect(v:v,board:board) }
                    }
                    if !BrowserSource.active(v) && !WebQuota.enabled(v) && board.clients[v] == nil {
                        FeedEditor(v:v,board:board)
                        if Feed.saved(v) == nil {
                            DisclosureGroup("备用 · 手动录入") { UsageImport(v:v,board:board) }
                        }
                    }
                } else {
                Section("连接") {
                    if v.vendor == .custom {
                        TextField("https://你的域名/余额接口",text:$url)
                        TextField("数字字段路径",text:$path)
                        Text("仅 GET、Bearer 和对象路径。密钥将发往上述地址，请只使用该站专用密钥。")
                    } else { Text(v.endpoint).font(.footnote) }
                    SecureField("API Key",text:$token)
                    Text("每次保存需重新填写。凭据只存本机钥匙串，不自动续期。请勿填写密码、Cookie 或刷新令牌。") .font(.footnote).foregroundColor(.secondary)
                }.textInputAutocapitalization(.never).autocorrectionDisabled()
                if !error.isEmpty { Text(error).foregroundColor(.orange) }
                Button("保存并查询") {
                    let address = v.vendor == .custom ? url : v.endpoint
                    let key = token.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !key.isEmpty, !key.contains(where: { $0.isWhitespace }), !account.contains(where: { $0.isNewline }), let u = URL(string:address), u.scheme == "https", let host = u.host, !host.isEmpty, u.user == nil, u.password == nil, u.fragment == nil, u.query == nil else { error = "请检查密钥及 HTTPS 地址（不带查询参数）"; return }
                    guard Vault.save(v,Account(token:key,url:address,path:path,account:account)) else { error = "钥匙串保存失败"; return }
                    board.clear(v); dismiss(); Task { await board.refresh() }
                }.disabled(board.busy)
                Button("移除凭据",role:.destructive) { remove = true }.disabled(board.busy)
                }
            }.navigationTitle(v.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("取消") { dismiss() } }
            .confirmationDialog("移除本机凭据？",isPresented:$remove) {
                Button("移除",role:.destructive) { if Vault.save(v,nil) { board.clear(v); dismiss() } else { error = "移除失败" } }
            }
            .onAppear { alias = v.title; if v.vendor != .claude && v.vendor != .codex, let a = Vault.read(v) { url = a.url; account = a.account; path = a.path } }
        }
    }
}
