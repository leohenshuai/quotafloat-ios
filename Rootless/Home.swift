// SPDX-License-Identifier: GPL-3.0-only
// Quota One, 2026-12-17. Added to the upstream iOS module by prepare.py.
#if os(iOS)
struct QuotaOneApp: App {
    var body: some Scene { WindowGroup { QuotaOneHome() } }
}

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
        NavigationStack {
            List {
                Section {
                    Button {
                        Task { await hud.force(visible.map(\.id)) }
                    } label: {
                        HStack {
                            Label("强制刷新全部",systemImage:"arrow.clockwise")
                            Spacer()
                            if hud.forcing { ProgressView() }
                        }
                    }.disabled(hud.forcing || visible.isEmpty)
                    if !hud.resultText.isEmpty { Text(hud.resultText).font(.caption).foregroundColor(.secondary) }
                    OneProviderTools(config:config)
                    NavigationLink { ProviderInstancesView() } label: { Label("添加与管理账号",systemImage:"person.crop.circle.badge.plus") }.disabled(!config.oneReady)
                    if visible.isEmpty && !config.instances.isEmpty { Text("供应商已停用，请在账号管理中启用。") }
                    ForEach(visible) { p in
                        Button { selection = QuotaSheetTarget(id:p.id) } label: {
                            HStack {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(p.label).foregroundColor(.primary)
                                    Text(vendorName(p)).font(.caption2).foregroundColor(.secondary)
                                }; Spacer()
                                if hud.chosen.values.contains(p.id) { Image(systemName:"pin.fill") }
                                Text(summary(p)).font(.caption.monospacedDigit()).multilineTextAlignment(.trailing).lineLimit(4)
                                Image(systemName:"chevron.right").font(.caption)
                            }
                        }
                    }
                } header: { Text("我的套餐") } footer: { Text("点账号查看额度，在下方勾选要同时显示的平台。") }
                Section {
                    ForEach(visible) { p in
                        if case .pools(let sid) = store.display(for:p), GlobalQuotaPublisher.slot(sid.vendor) != nil {
                            Toggle(isOn:Binding(get:{ hud.chosen.values.contains(p.id) },set:{ hud.select(p.id,sid,$0) })) {
                                Text(vendorName(p) + " · " + p.label)
                            }
                        }
                    }
                } header: { Text("悬浮显示 · 已选 \(hud.chosen.count) 家") } footer: { Text("同时显示不同厂商。同厂商切换账号只替换该行。订阅显示已用和剩余，钱包仅显示首个可用币种余额。数据由本机通知传递，其他本机进程可能读取。") }
                Section {
                    Toggle("独立后台查询",isOn:Binding(get:{ background.enabled },set:{ background.toggle($0,hud);hud.publishStyle() }))
                    if background.enabled {
                        Button("检查后台服务") { background.inspect() }
                    }
                    if !background.message.isEmpty { Text(background.message).font(.caption).foregroundColor(.secondary) }
                } header: { Text("后台服务 · 实验版") } footer: {
                    Text("只查已勾选账号。后台使用系统网络直连厂商，不继承 App 专用代理。锁屏降频，解锁后按需补查。到期授权需回到 App 续期。关闭开关停止查询，不影响前台刷新。")
                }
                Section("桌面悬浮窗") {
                    if !hud.chosen.isEmpty { Button("关闭悬浮窗",role:.destructive) { hud.stop() } }
                    if !hud.status.isEmpty { Text(hud.status).font(.caption) }
                    Stepper("窗口大小  \(size)%",value:$size,in:75...135,step:5)
                    Stepper("不透明度  \(alpha)%",value:$alpha,in:40...100,step:5)
                    Picker("进度条",selection:$color) {
                        Text("薄荷绿").tag(0); Text("蓝色").tag(1); Text("紫色").tag(2); Text("粉色").tag(3)
                    }
                    Stepper("橙色预警  ≤ \(threshold)%",value:$threshold,in:0...50,step:5)
                    Picker("空闲收起",selection:$dockSeconds) {
                        Text("关闭").tag(0)
                        ForEach([5,10,15,30,60],id:\.self) { i in Text("\(i) 秒").tag(i) }
                    }
                    Picker("贴边位置",selection:$dockEdge) {
                        Text("就近").tag(0); Text("左侧").tag(1); Text("右侧").tag(2)
                    }.pickerStyle(.segmented)
                    Toggle("极窄贴边",isOn:$narrowDock)
                    if narrowDock { Text("收起时只显示厂商简称、余额和细进度条，展开不变。") .font(.caption).foregroundColor(.secondary) }
                    Picker("贴边显示",selection:dockMode) {
                        Text("自动轮播").tag(-1)
                        Text("同时显示全部厂商").tag(-2)
                        Text("固定所选厂商").tag(1)
                    }
                    if selectedDockMask != 0 {
                        DisclosureGroup("固定厂商 · 已选 \(selectedDockMask.nonzeroBitCount) 家") {
                            ForEach(dockOptions,id:\.self) { slot in
                                Toggle(dockName(slot) + (hud.chosen[slot] == nil ? "（未勾选显示）" : ""),isOn:Binding(get:{ selectedDockMask & (1 << slot) != 0 },set:{ enabled in
                                    let previous=selectedDockMask
                                    dockVendor = -1; dockAll=false
                                    dockMask=enabled ? previous | (1 << slot) : previous & ~(1 << slot)
                                })).disabled(hud.chosen[slot] == nil && selectedDockMask & (1 << slot) == 0)
                            }
                        }
                        Text("收起时同时显示所选厂商；展开仍显示全部勾选项。未更新额度不会替换为其他厂商。取消最后一家恢复轮播。") .font(.caption).foregroundColor(.secondary)
                    }
                    Toggle("锁定悬浮窗",isOn:$fixed)
                    if fixed { Text("已锁定：触摸、拖动、长按和空闲收起均停用。返回此处解锁，额度仍刷新。") .font(.caption).foregroundColor(.secondary) }
                    Picker("周期及贴边轮换",selection:$interval) { ForEach([3,5,10,15,30],id:\.self) { i in Text("\(i) 秒").tag(i) } }
                    Picker("检查刷新",selection:$refresh) { ForEach([5,10,15,30],id:\.self) { i in Text("\(i) 分钟").tag(i) } }
                    Text("拖动定位 · 轻点贴边或展开 · 长按关闭。仅操作浮窗会重置空闲计时。进度条表示剩余比例。后台服务关闭或不可用时，应用挂起会停止查询。后台开启时，15 分钟以上显示“旧”，超过 1 小时或已重置不显示；关闭时 15 分钟隐藏。实际请求受服务商限频和原生额度策略约束。") .font(.footnote).foregroundColor(.secondary)
                }
                Section { Text("基于 OpenMinis 的非官方独立版本 · GPLv3").font(.caption) }
            }
            .navigationTitle("余量窗")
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
            .onChange(of:[size,alpha,color,interval,threshold,refresh,dockSeconds,dockEdge,dockAll ? 1 : 0,fixed ? 1 : 0,dockVendor,dockMask,narrowDock ? 1 : 0]) { _ in sendStyle() }
        }.tint(.mint).preferredColorScheme(.dark)
    }
    private func sendStyle() {
        hud.configure(size:size,alpha:alpha,color:color,interval:interval,threshold:threshold,refresh:refresh,dockSeconds:dockSeconds,dockEdge:dockEdge,dockAll:dockAll,fixed:fixed,dockMask:selectedDockMask,narrowDock:narrowDock)
        if !hud.chosen.isEmpty { background.sync(hud) }
    }
    private func refreshVisible() {
        guard config.oneReady else { return }
        for p in visible { store.refreshIfDue(instanceId:p.id,reason:"quota-home") }
    }
    private func vendorName(_ p:ProviderInstance) -> String {
        if URL(string:p.customBaseURL ?? "")?.host?.lowercased() == "open.bigmodel.cn" { return "智谱 AI" }
        return p.providerType.displayName
    }
    private func summary(_ p:ProviderInstance) -> String {
        guard case .pools(let sid) = store.display(for:p) else { return "查看详情" }
        let policy = QuotaFreshnessPolicy(), now = Date()
        let pools=store.pools(of:sid)
        if let slot=GlobalQuotaPublisher.slot(sid.vendor),slot>=3,let wallet=GlobalQuotaPublisher.preferredWallet(pools,now:now),let amount=wallet.amounts?.remaining { return QuotaFormat.amount(amount,unit:wallet.unit) }
        for pool in pools where pool.kind != .rateLimit {
            if sid.vendor == .codexSubscription && pool.id != QuotaPoolKey(subject:sid,family:"codex") { continue }
            var labels = [String]()
            for w in pool.windows where policy.freshness(of:w,now:now) == .fresh {
                if let u = w.utilization(poolKind:pool.kind,unlimited:pool.unlimited) {
                    let used = NSDecimalNumber(decimal:u.percent).doubleValue
                    if used.isFinite && used >= 0 {
                        let left = Int(max(0,100-used))
                        labels.append(QuotaFormat.windowLabel(w)+" 已用 \(100-left)% · 剩余 \(left)%")
                    }
                }
            }
            if !labels.isEmpty { return labels.prefix(2).joined(separator:"\n") }
            if let amount = pool.amounts?.remaining, policy.freshness(ofAmountsIn:pool,now:now) == .fresh { return QuotaFormat.amount(amount,unit:pool.unit) }
        }
        return "等待更新"
    }
}
#endif
