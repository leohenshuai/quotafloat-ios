#if os(iOS)
import UniformTypeIdentifiers

private struct OneImportItem {
    let json:String
    let summary:String
}

// Home offers recovery only. All imports live under the provider-management menu.
@MainActor private struct OneProviderTools: View {
    @ObservedObject var config:ProviderConfigStore
    @State private var restore=[ProviderInstance]()
    @State private var confirming=false
    @State private var result=""
    var body:some View {
        DisclosureGroup("供应商保护与恢复") {
            Text(config.oneHealth).font(.caption)
            Text("仅在本机保存供应商目录和原始 ID，不另存密钥。若原凭据丢失仍须重新授权。") .font(.caption).foregroundColor(.secondary)
            Button("查找缺失的供应商") {
                do {
                    restore=try config.oneRecoverable()
                    result=restore.isEmpty ? "没有可恢复的缺失供应商" : "找到 \(restore.count) 个缺失供应商"
                    confirming = !restore.isEmpty
                } catch { result="暂时无法读取本机备份，请解锁后重试" }
            }.disabled(!config.oneReady)
            if !result.isEmpty { Text(result).font(.caption) }
        }.sheet(isPresented:$confirming,onDismiss:{ restore=[] }) {
            NavigationStack {
                List {
                    ForEach(restore) { p in Text(p.providerType.displayName+" · "+p.label) }
                    Text("只补回缺失的供应商 ID，不替换现有配置。") .font(.caption)
                }.navigationTitle("确认恢复").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { confirming=false } }
                    ToolbarItem(placement:.confirmationAction) { Button("恢复") {
                        do { let n=try config.oneRecover(Set(restore.map(\.id)));result="已恢复 \(n) 个供应商，请核对授权状态" }
                        catch { result="恢复未确认写入，请保留原文件并检查列表" }
                        confirming=false
                    }.disabled(!config.oneReady) }
                }
            }
        }
    }
}

@MainActor struct OneProviderImport:ViewModifier {
    @ObservedObject var config:ProviderConfigStore
    @Binding var picking:Bool
    func body(content:Content)->some View {
        content.sheet(isPresented:$picking) { OneImportScreen(config:config) }
    }
}

// Outlives the screen: a rebuilt view must not lose what was picked.
@MainActor private final class OneImportSession:ObservableObject {
    static let shared=OneImportSession()
    static let idle="请选择供应商 JSON 文件，或粘贴内容。"
    @Published var items=[OneImportItem]()
    @Published var result=OneImportSession.idle
    @Published var completed=false
    func reset(){items=[];result=Self.idle;completed=false}
}

@MainActor private struct OneImportScreen:View {
    @ObservedObject private var session=OneImportSession.shared
    @ObservedObject var config:ProviderConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var multiple=false
    @State private var pasted=""
    var body:some View {
        NavigationStack {
            Form {
                Section("导入方式") {
                    Toggle("批量选择文件",isOn:$multiple).disabled(completed)
                    if multiple { Text("选中所需文件后，点击系统选择器的打开或完成按钮。") .font(.caption) }
                    Button { pick() } label: { Label("选择 JSON 文件",systemImage:"folder") }.disabled(completed || !config.oneReady)
                    if !completed && items.isEmpty {
                        TextEditor(text:$pasted).frame(minHeight:100).autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive()
                        Button("解析粘贴内容") { let data=Data(pasted.utf8);pasted="";prepare([data]) }.disabled(pasted.isEmpty || pasted.utf8.count>8_388_608 || !config.oneReady)
                    }
                    Text("只使用可信的 Minis 供应商导出文件，内容可能包含密钥。") .font(.caption).foregroundColor(.secondary)
                }
                Section("导入状态") { Text(result).font(.subheadline) }
                if !items.isEmpty {
                    Section {
                        ForEach(items.indices,id:\.self) { i in Text(items[i].summary) }
                        Button("确认导入 \(items.count) 个供应商") { commit() }.disabled(!config.oneReady || completed)
                        Button("清除预览",role:.cancel) { items=[];result="已清除预览" }
                    } header: { Text("核对厂商与域名") } footer: { Text("同名账号由 Minis 原生导入器自动改名，不覆盖现有账号。") }
                }
            }.navigationTitle("导入供应商").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(completed ? "完成" : "关闭") { session.reset();dismiss() } } }
        }
    }
    private var items:[OneImportItem] { get {session.items} nonmutating set {session.items=newValue} }
    private var result:String { get {session.result} nonmutating set {session.result=newValue} }
    private var completed:Bool { get {session.completed} nonmutating set {session.completed=newValue} }
    private func pick() {
        OneCopyPicker.present(multiple:multiple,stage:{ session.result=$0 }) { value in
            switch value {
            case .success(let files):
                if files.isEmpty { session.result="已取消文件选择" } else { prepare(files) }
            case .failure(let e): session.items=[];session.result=e.text
            }
        }
    }
    private func prepare(_ files:[Data]) {
        items=[];completed=false
        var batch=[OneImportItem]()
        for (idx,data) in files.enumerated() {
            guard let object=try? JSONSerialization.jsonObject(with:data) else { result="第 \(idx+1) 个文件已读取，但不是有效 JSON。请从 Minis 重新导出。";return }
            typealias Row=[String:Any]
            let rows:[Row]
            if let a=object as? [Row] { rows=a }
            else if let row=object as? Row { rows=[row] }
            else { rows=[] }
            guard !rows.isEmpty,rows.count+batch.count<=100 else {result="仅支持 1 至 100 个供应商对象";return}
            for row in rows {
                guard let type=row["providerType"] as? String,ProviderType(rawValue:type) != nil,
                      let label=row["label"] as? String,!label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      let raw=try? JSONSerialization.data(withJSONObject:row),let json=String(data:raw,encoding:.utf8) else { result="文件已读取，但供应商类型不支持或缺少名称。请选择 Minis 导出的供应商 JSON，而非完整备份。";return }
                var host="默认地址"
                if let s=row["customBaseURL"] as? String,!s.isEmpty {
                    guard let u=URL(string:s),let domain=u.host,u.scheme=="https",u.user==nil,u.password==nil else { result="自定义地址必须使用 HTTPS 且不能带登录信息";return }
                    host=domain
                }
                batch.append(OneImportItem(json:json,summary:label+" · "+type+"\n"+host))
            }
        }
        items=batch;result="已读取 \(files.count) 份文件/文本，识别 \(batch.count) 个供应商。请核对后确认导入。"
    }
    private func commit() {
        guard config.oneReady,!completed,!items.isEmpty else {return}
        let count=items.count
        let n=items.reduce(0) { $0 + (config.importInstanceJSON($1.json) == nil ? 0 : 1) }
        items=[];pasted="";completed=true
        result=config.oneSaved() ? "已导入 \(n) 个 · 跳过 \(count-n) 个。返回列表并刷新核对授权。" : "未能确认写入，请保留原文件，勿重复导入。"
    }
}
#endif
