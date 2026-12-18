// SPDX-License-Identifier: GPL-3.0-only
// Quota One, 2026-12-17. Added to the upstream iOS module by prepare.py.
#if os(iOS)
@main
struct QuotaOneApp: App {
    var body: some Scene { WindowGroup { QuotaOneHome() } }
}

@MainActor private struct QuotaOneHome: View {
    @ObservedObject var config = ProviderConfigStore.shared
    @ObservedObject var store = QuotaStore.shared
    @ObservedObject var hud = GlobalQuotaPublisher.shared
    @Environment(\.scenePhase) private var phase
    @State private var selection: QuotaSheetTarget?
    @AppStorage("qh.size") var size = 100
    @AppStorage("qh.alpha") var alpha = 90
    @AppStorage("qh.color") var color = 0
    @AppStorage("qh.interval") var interval = 5
    @AppStorage("qh.refresh") var refresh = 10
    @AppStorage("qh.dockSeconds") var dockSeconds = 10
    @AppStorage("qh.dockEdge") var dockEdge = 0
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
                    Picker("周期及贴边轮换",selection:$interval) { ForEach([3,5,10,15,30],id:\.self) { i in Text("\(i) 秒").tag(i) } }
                    Picker("检查刷新",selection:$refresh) { ForEach([5,10,15,30],id:\.self) { i in Text("\(i) 分钟").tag(i) } }
                    Text("拖动定位 · 轻点贴边或展开 · 长按关闭。仅操作浮窗会重置空闲计时。进度条表示剩余比例。系统暂停应用时不保证刷新，超过 15 分钟的读数隐藏。实际请求受服务商限频和原生额度策略约束。") .font(.footnote).foregroundColor(.secondary)
                }
                Section { Text("基于 OpenMinis 的非官方独立版本 · GPLv3").font(.caption) }
            }
            .navigationTitle("余量窗")
            .sheet(item:$selection) { target in QuotaDetailSheet(instanceId:target.id) }
            .onAppear { store.start(); refreshVisible(); sendStyle() }
            .onChange(of:phase) { if $0 == .active { refreshVisible(); sendStyle() } }
            .onChange(of:[size,alpha,color,interval,threshold,refresh,dockSeconds,dockEdge]) { _ in sendStyle() }
        }.tint(.mint).preferredColorScheme(.dark)
    }
    private func sendStyle() {
        hud.configure(size:size,alpha:alpha,color:color,interval:interval,threshold:threshold,refresh:refresh,dockSeconds:dockSeconds,dockEdge:dockEdge)
    }
    private func refreshVisible() {
        for p in visible { store.refreshIfDue(instanceId:p.id,reason:"quota-home") }
    }
    private func vendorName(_ p:ProviderInstance) -> String {
        if URL(string:p.customBaseURL ?? "")?.host?.lowercased() == "open.bigmodel.cn" { return "智谱 AI" }
        return p.providerType.displayName
    }
    private func summary(_ p:ProviderInstance) -> String {
        guard case .pools(let sid) = store.display(for:p) else { return "查看详情" }
        let policy = QuotaFreshnessPolicy(), now = Date()
        for pool in store.pools(of:sid) where pool.kind != .rateLimit {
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
