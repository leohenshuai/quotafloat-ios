// SPDX-License-Identifier: GPL-3.0-only
// Quota One, 2026-12-17. Added to the upstream iOS module by prepare.py.
#if os(iOS)
struct QuotaOneApp: App {
    var body: some Scene { WindowGroup { QuotaOneHome() } }
}

private struct OneWindow { let label:String; let left:Int; let reset:Date?; var short = false }

@MainActor private struct QuotaOneHome: View {
    @ObservedObject var config = ProviderConfigStore.shared
    @ObservedObject var store = QuotaStore.shared
    @ObservedObject private var background = OneBackground.shared
    @ObservedObject var hud = GlobalQuotaPublisher.shared
    @Environment(\.scenePhase) private var phase
    @State private var selection: QuotaSheetTarget?
    @AppStorage("qh.size") var size = 100
    @AppStorage("qh.alpha") var alpha = 90
    @AppStorage("qh.color") var color = 0
    @AppStorage("qh.interval") var interval = 5
    @AppStorage("qh.refresh") var refresh = 10
    @AppStorage("qh.dockSeconds") var dockSeconds = 10
    @AppStorage("qh.narrowDock") var narrowDock = false
    @AppStorage("qh.hideLandscape") var hideLandscape = true
    @AppStorage("qh.dockEdge") var dockEdge = 0
    @AppStorage("qh.dockAll") var dockAll = false
    @AppStorage("qh.dockVendor") var dockVendor = -1
    @AppStorage("qh.dockMask") var dockMask = -1
    private var selectedDockMask:Int {
        dockMask >= 0 ? dockMask & 255 : ((0..<8).contains(dockVendor) ? 1 << dockVendor : 0)
    }
    private var dockMode: Binding<Int> {
        Binding(get:{ selectedDockMask != 0 ? 1 : (dockAll ? -2 : -1) },set:{ value in
            dockAll = value == -2
            dockVendor = -1
            dockMask = value == 1 ? (hud.chosen.keys.sorted().first.map { 1 << $0 } ?? 0) : 0
        })
    }
    private var dockOptions:[Int] {
        (0..<8).filter { hud.chosen[$0] != nil || selectedDockMask & (1 << $0) != 0 }
    }
    private func dockName(_ slot:Int) -> String {
        let names=["OpenAI","Claude","Kimi Code","DeepSeek","Moonshot","硅基流动","OpenRouter","智谱 AI"]
        return names.indices.contains(slot) ? names[slot] : "未知厂商"
    }
    @AppStorage("qh.fixed") var fixed = false
    @AppStorage("qh.threshold") var threshold = 10
    private var visible:[ProviderInstance] { config.instances.filter { $0.isEnabled } }
    var body: some View {
        TabView {
            quotaTab.tabItem { Label("额度",systemImage:"gauge.medium") }
            hudTab.tabItem { Label("悬浮窗",systemImage:"macwindow.on.rectangle") }
            settingsTab.tabItem { Label("设置",systemImage:"gearshape") }
        }
        .tint(.mint).preferredColorScheme(.dark)
        .sheet(item:$selection) { target in QuotaDetailSheet(instanceId:target.id) }
        .onAppear { store.start(); background.phase(phase == .active); refreshVisible(); sendStyle(); background.restore(hud) }
        .onChange(of:phase) { background.phase($0 == .active); if $0 == .active { refreshVisible(); sendStyle(); background.restore(hud) } }
        .onChange(of:config.oneReady) { ready in
            if ready { refreshVisible(); background.restore(hud) }
        }
        .onChange(of:store.revision) { _ in background.restore(hud) }
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()) { _ in
            if phase == .active && background.enabled { background.phase(true) }
        }
        .onChange(of:[size,alpha,color,interval,threshold,refresh,dockSeconds,dockEdge,dockAll ? 1 : 0,fixed ? 1 : 0,dockVendor,dockMask,narrowDock ? 1 : 0,hideLandscape ? 1 : 0]) { _ in sendStyle() }
    }

    // MARK: 额度

    private var quotaTab: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing:12) {
                    if !hud.resultText.isEmpty { Text(hud.resultText).font(.footnote).foregroundColor(.secondary) }
                    if visible.isEmpty { emptyState }
                    ForEach(visible) { p in card(p) }
                }.padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .refreshable { await hud.force(visible.map(\.id)) }
            .navigationTitle("余量窗")
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    if hud.forcing { ProgressView() } else {
                        Button { Task { await hud.force(visible.map(\.id)) } } label: { Image(systemName:"arrow.clockwise") }
                            .disabled(visible.isEmpty).accessibilityLabel("强制刷新全部")
                    }
                }
                ToolbarItem(placement:.navigationBarTrailing) {
                    NavigationLink { ProviderInstancesView() } label: { Image(systemName:"plus") }
                        .disabled(!config.oneReady).accessibilityLabel("添加与管理账号")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing:10) {
            Image(systemName:"gauge.medium").font(.system(size:40)).foregroundColor(.mint)
            Text(config.instances.isEmpty ? "还没有账号" : "供应商已停用").font(.headline)
            Text(config.instances.isEmpty ? "点右上角 ＋ 添加或导入" : "请在账号管理中启用").font(.footnote).foregroundColor(.secondary)
        }.frame(maxWidth:.infinity).padding(.vertical,60)
    }

    private func card(_ p:ProviderInstance) -> some View {
        let info = reading(p)
        let pinned = hud.chosen.values.contains(p.id)
        return VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.firstTextBaseline) {
                VStack(alignment:.leading,spacing:2) {
                    Text(vendorName(p)).font(.headline)
                    if p.label != vendorName(p) { Text(p.label).font(.caption).foregroundColor(.secondary) }
                }
                Spacer()
                if case .pools(let sid) = store.display(for:p), GlobalQuotaPublisher.slot(sid.vendor) != nil {
                    Button { hud.select(p.id,sid,!pinned) } label: {
                        Label(pinned ? "悬浮中" : "悬浮",systemImage:pinned ? "pin.fill" : "pin")
                            .font(.caption.weight(.semibold)).padding(.horizontal,10).padding(.vertical,6)
                            .background(Capsule().fill(pinned ? Color.mint.opacity(0.18) : Color.white.opacity(0.07)))
                    }.buttonStyle(.plain).foregroundColor(pinned ? .mint : .secondary)
                }
            }
            if let money = info.money {
                Text(money).font(.system(size:30,weight:.bold,design:.rounded)).monospacedDigit()
            }
            ForEach(info.windows.indices,id:\.self) { i in windowRow(info.windows[i],second:info.windows[i].short) }
            if info.money == nil && info.windows.isEmpty { Text(info.note).font(.footnote).foregroundColor(.secondary) }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius:20,style:.continuous).fill(Color(red:0.086,green:0.11,blue:0.149)))
        .contentShape(RoundedRectangle(cornerRadius:20,style:.continuous))
        .onTapGesture { selection = QuotaSheetTarget(id:p.id) }
    }

    private func windowRow(_ w:OneWindow,second:Bool) -> some View {
        let tint: Color = w.left <= threshold ? .orange : (second ? Color(red:0.48,green:0.66,blue:1) : .mint)
        return VStack(alignment:.leading,spacing:5) {
            HStack(spacing:10) {
                Text(w.label).font(.caption).foregroundColor(.secondary).frame(width:40,alignment:.leading)
                GeometryReader { g in
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.white.opacity(0.09))
                        Capsule().fill(tint).frame(width:g.size.width * CGFloat(w.left) / 100)
                    }
                }.frame(height:5)
                Text("\(w.left)%").font(.system(.body,design:.rounded).weight(.bold)).monospacedDigit().frame(width:52,alignment:.trailing)
            }
            HStack(spacing:4) {
                Text("已用 \(100 - w.left)%")
                if let reset = w.reset, reset > Date() { Text("·"); Text(reset,style:.relative); Text("后重置") }
            }.font(.caption2).foregroundColor(.secondary).padding(.leading,50)
        }
        .accessibilityElement(children:.combine)
    }

    // MARK: 悬浮窗

    private var hudTab: some View {
        NavigationStack {
            List {
                Section {
                    if hud.chosen.isEmpty {
                        Text("在「额度」页点卡片上的「悬浮」选择厂商。").font(.footnote).foregroundColor(.secondary)
                    } else {
                        ForEach(visible) { p in
                            if case .pools(let sid) = store.display(for:p), hud.chosen.values.contains(p.id) {
                                Toggle(vendorName(p),isOn:Binding(get:{ true },set:{ hud.select(p.id,sid,$0) }))
                            }
                        }
                        Button("关闭悬浮窗",role:.destructive) { hud.stop() }
                    }
                    if !hud.status.isEmpty { Text(hud.status).font(.caption).foregroundColor(.secondary) }
                } header: { Text("正在显示 · \(hud.chosen.count) 家") }
                Section("外观") {
                    sliderRow("大小",value:$size,range:75...135)
                    sliderRow("不透明度",value:$alpha,range:40...100)
                    HStack {
                        Text("主色")
                        Spacer()
                        ForEach(0..<4,id:\.self) { i in
                            Button { color = i } label: {
                                Circle().fill(swatch(i)).frame(width:26,height:26)
                                    .overlay(Circle().stroke(Color.white,lineWidth:color == i ? 2 : 0).padding(-3))
                            }.buttonStyle(.plain).padding(.leading,10)
                                .accessibilityLabel(["薄荷绿","蓝色","紫色","粉色"][i])
                        }
                    }
                    Stepper("橙色预警  ≤ \(threshold)%",value:$threshold,in:0...50,step:5)
                }
                Section {
                    Picker("贴边位置",selection:$dockEdge) {
                        Text("就近").tag(0); Text("左侧").tag(1); Text("右侧").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("空闲收起",selection:$dockSeconds) {
                        Text("关闭").tag(0)
                        ForEach([5,10,15,30,60],id:\.self) { i in Text("\(i) 秒").tag(i) }
                    }
                    Toggle("极窄贴边",isOn:$narrowDock)
                    Toggle("横屏自动隐藏",isOn:$hideLandscape)
                    Picker("贴边显示",selection:dockMode) {
                        Text("自动轮播").tag(-1)
                        Text("同时显示全部厂商").tag(-2)
                        Text("固定所选厂商").tag(1)
                    }
                    if selectedDockMask != 0 {
                        ForEach(dockOptions,id:\.self) { slot in
                            Toggle(dockName(slot) + (hud.chosen[slot] == nil ? "（未勾选显示）" : ""),isOn:Binding(get:{ selectedDockMask & (1 << slot) != 0 },set:{ enabled in
                                let previous=selectedDockMask
                                dockVendor = -1; dockAll=false
                                dockMask=enabled ? previous | (1 << slot) : previous & ~(1 << slot)
                            })).disabled(hud.chosen[slot] == nil && selectedDockMask & (1 << slot) == 0)
                        }
                    }
                    if selectedDockMask == 0 && !dockAll {
                        Picker("轮播间隔",selection:$interval) { ForEach([3,5,10,15,30],id:\.self) { i in Text("\(i) 秒").tag(i) } }
                    }
                } header: { Text("贴边") } footer: { Text("收起后是双环：外圈 5 小时，内圈每周。钱包显示余额。") }
                Section {
                    Toggle("锁定并触摸穿透",isOn:$fixed)
                } footer: { Text(fixed ? "已锁定：点击会穿过悬浮窗。在这里解锁。" : "拖动定位，轻点展开或收起，长按关闭。") }
            }
            .navigationTitle("悬浮窗")
        }
    }

    private func swatch(_ i:Int) -> Color {
        [Color(red:0.37,green:0.88,blue:0.75),Color(red:0.48,green:0.66,blue:1),Color(red:0.73,green:0.61,blue:1),Color(red:1,green:0.56,blue:0.75)][i & 3]
    }
    private func sliderRow(_ title:String,value:Binding<Int>,range:ClosedRange<Double>) -> some View {
        VStack(spacing:2) {
            HStack { Text(title); Spacer(); Text("\(value.wrappedValue)%").monospacedDigit().foregroundColor(.secondary) }
            Slider(value:Binding(get:{ Double(value.wrappedValue) },set:{ value.wrappedValue = Int($0.rounded()) }),in:range,step:5)
                .accessibilityLabel(title)
        }
    }

    // MARK: 设置

    private var settingsTab: some View {
        NavigationStack {
            List {
                Section("账号") {
                    NavigationLink { ProviderInstancesView() } label: { Label("添加与管理账号",systemImage:"person.crop.circle.badge.plus") }.disabled(!config.oneReady)
                    OneProviderTools(config:config)
                }
                Section {
                    Toggle("独立后台查询",isOn:Binding(get:{ background.enabled },set:{ background.toggle($0,hud);hud.publishStyle() }))
                    if background.enabled { Button("检查后台服务") { background.inspect() } }
                    if !background.message.isEmpty { Text(background.message).font(.caption).foregroundColor(.secondary) }
                    Picker("检查刷新",selection:$refresh) { ForEach([5,10,15,30],id:\.self) { i in Text("\(i) 分钟").tag(i) } }
                } header: { Text("刷新") } footer: {
                    Text("后台只查悬浮中的账号，直连厂商，锁屏降频。授权到期需回到 App 续期。数据超过 15 分钟标记为旧，超过 1 小时隐藏；关闭后台时 15 分钟隐藏。")
                }
                Section { Text("基于 OpenMinis 的非官方独立版本 · GPLv3").font(.caption) }
            }
            .navigationTitle("设置")
        }
    }

    private func reading(_ p:ProviderInstance) -> (money:String?,windows:[OneWindow],note:String) {
        guard case .pools(let sid) = store.display(for:p) else { return (nil,[],"点按查看详情") }
        let policy = QuotaFreshnessPolicy(), now = Date()
        let pools=store.pools(of:sid)
        if let slot=GlobalQuotaPublisher.slot(sid.vendor),slot>=3,let wallet=GlobalQuotaPublisher.preferredWallet(pools,now:now),let amount=wallet.amounts?.remaining { return (QuotaFormat.amount(amount,unit:wallet.unit),[],"") }
        for pool in pools where pool.kind != .rateLimit {
            if sid.vendor == .codexSubscription && pool.id != QuotaPoolKey(subject:sid,family:"codex") { continue }
            var rows = [OneWindow]()
            for w in pool.windows where policy.freshness(of:w,now:now) == .fresh {
                if let u = w.utilization(poolKind:pool.kind,unlimited:pool.unlimited) {
                    let used = NSDecimalNumber(decimal:u.percent).doubleValue
                    if used.isFinite && used >= 0 {
                        rows.append(OneWindow(label:QuotaFormat.windowLabel(w),left:Int(max(0,100-used)),reset:w.resetsAt,short:(w.duration ?? 86400) < 86400 || w.id == "5h"))
                    }
                }
            }
            if !rows.isEmpty { return (nil,Array(rows.prefix(2)),"") }
            if let amount = pool.amounts?.remaining, policy.freshness(ofAmountsIn:pool,now:now) == .fresh { return (QuotaFormat.amount(amount,unit:pool.unit),[],"") }
        }
        return (nil,[],"等待更新")
    }
    private func sendStyle() {
        hud.configure(size:size,alpha:alpha,color:color,interval:interval,threshold:threshold,refresh:refresh,dockSeconds:dockSeconds,dockEdge:dockEdge,dockAll:dockAll,fixed:fixed,dockMask:selectedDockMask,narrowDock:narrowDock,hideLandscape:hideLandscape)
        if !hud.chosen.isEmpty { background.sync(hud) }
    }
    private func refreshVisible() {
        guard config.oneReady else { return }
        for p in visible { store.refreshIfDue(instanceId:p.id,reason:"quota-home") }
    }
    private func vendorName(_ p:ProviderInstance) -> String {
        // OpenAI-compatible accounts (DeepSeek, Kimi…) must show the detected vendor, not the protocol.
        if case .pools(let sid) = store.display(for:p), let slot = GlobalQuotaPublisher.slot(sid.vendor) { return dockName(slot) }
        if URL(string:p.customBaseURL ?? "")?.host?.lowercased() == "open.bigmodel.cn" { return "智谱 AI" }
        return p.providerType.displayName
    }
}
#endif
