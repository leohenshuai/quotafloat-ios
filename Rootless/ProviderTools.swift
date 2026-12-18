#if os(iOS)
import UniformTypeIdentifiers

private struct OneImportItem {
    let json:String
    let summary:String
}
@MainActor private struct OneProviderTools: View {
    @ObservedObject var config:ProviderConfigStore
    @State private var picking = false
    var body:some View {
        Button { picking=true } label: { Label("导入 Minis 供应商 JSON",systemImage:"square.and.arrow.down") }
            .disabled(!config.oneReady)
            .modifier(OneProviderImport(config:config,picking:$picking,showRecovery:true))
    }
}

@MainActor struct OneProviderImport:ViewModifier {
    @ObservedObject var config:ProviderConfigStore
    @Binding var picking:Bool
    var showRecovery=false
    @State private var items = [OneImportItem]()
    @State private var restore = [ProviderInstance]()
    @State private var preview = false
    @State private var result = ""
    @State private var showResult=false
    @State private var queued:Result<[Data],OneFileError>?
    @State private var paste=false
    @State private var pasted=""
    func body(content:Content)->some View {
        Group {
            content
            if showRecovery {
            Button { paste=true } label: { Label("粘贴供应商 JSON",systemImage:"doc.on.clipboard") }.disabled(!config.oneReady)
            DisclosureGroup("供应商保护与恢复") {
                Text(config.oneHealth).font(.caption)
                Text("仅在本机保存供应商目录和原始 ID，不另存密钥。若原凭据丢失仍须重新授权。") .font(.caption).foregroundColor(.secondary)
                Button("查找缺失的供应商") { recover() }.disabled(!config.oneReady)
            }
            }
        }
        .sheet(isPresented:$picking,onDismiss:{
            guard let batch=queued else {return}
            queued=nil
            switch batch {
            case .success(let files): if !files.isEmpty { prepare(files) }
            case .failure(let e): result=e.text;showResult=true
            }
        }) {
            OneCopyPicker { value in queued=value;picking=false }
        }
        .sheet(isPresented:$paste,onDismiss:{
            if let batch=queued { queued=nil;if case .success(let data)=batch {prepare(data)} }
            pasted=""
        }) {
            NavigationStack {
                VStack {
                    Text("仅粘贴你自己信任的 Minis 供应商 JSON。内容可能含密钥，不会自动发到聊天。") .font(.caption).padding()
                    TextEditor(text:$pasted).autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive().padding()
                }.navigationTitle("粘贴 JSON").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement:.cancellationAction) { Button("取消") { paste=false } }
                        ToolbarItem(placement:.confirmationAction) { Button("下一步") { queued = .success([Data(pasted.utf8)]);paste=false }.disabled(pasted.isEmpty || pasted.utf8.count>8_388_608) }
                    }
            }
        }
        .alert("供应商导入与恢复",isPresented:$showResult) { Button("关闭",role:.cancel) {} } message: { Text(result) }
        .sheet(isPresented:$preview,onDismiss:{ items=[];restore=[];if !result.isEmpty { showResult=true } }) {
            NavigationStack {
                List {
                    Section {
                        ForEach(items.indices,id:\.self) { i in Text(items[i].summary) }
                        ForEach(restore) { p in Text(p.providerType.displayName + " · " + p.label) }
                    } footer: {
                        Text(restore.isEmpty ? "请核对厂商与域名。只导入可信文件，密钥可能用于请求配置的服务商。同名账号会自动改名，不覆盖原账号。" : "只补回缺失的供应商 ID，不替换现有配置。")
                    }
                }
                .navigationTitle(restore.isEmpty ? "确认导入" : "确认恢复").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { preview=false } }
                    ToolbarItem(placement:.confirmationAction) { Button(restore.isEmpty ? "导入" : "恢复") { commit() }.disabled(!config.oneReady) }
                }
            }
        }
    }
    private func prepare(_ files:[Data]) {
        result=""
        var batch=[OneImportItem]()
        for (idx,data) in files.enumerated() {
            guard let object=try? JSONSerialization.jsonObject(with:data) else { result="第 \(idx+1) 个文件已读取，但不是有效 JSON。请从 Minis 重新导出。";showResult=true;return }
            typealias Row=[String:Any]
            let rows:[Row]
            if let a=object as? [Row] { rows=a }
            else if let row=object as? Row { rows=[row] }
            else {rows=[]}
            guard !rows.isEmpty,rows.count+batch.count<=100 else {result="仅支持 1 至 100 个供应商对象";showResult=true;return}
            for row in rows {
                guard let type=row["providerType"] as? String,let label=row["label"] as? String,
                      !label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      let raw=try? JSONSerialization.data(withJSONObject:row),let json=String(data:raw,encoding:.utf8) else {result="文件已读取，但缺少供应商类型或名称。请选择 Minis 导出的供应商 JSON，而非完整备份。";showResult=true;return}
                var host="默认地址"
                if let s=row["customBaseURL"] as? String,!s.isEmpty {
                    guard let u=URL(string:s),let domain=u.host,u.scheme=="https",u.user==nil,u.password==nil else { result="自定义地址必须使用 HTTPS 且不能带登录信息";showResult=true;return }
                    host=domain
                }
                batch.append(OneImportItem(json:json,summary:label+" · "+type+"\n"+host))
            }
        }
        items=batch;restore=[];preview=true
    }
    private func recover() {
        result="";defer { if !result.isEmpty {showResult=true} }
        do {
            items=[];restore=try config.oneRecoverable()
            if restore.isEmpty { result="没有可恢复的缺失供应商" } else { preview=true }
        } catch { result="暂时无法读取本机备份，请解锁后重试" }
    }
    private func commit() {
        guard config.oneReady else { return }
        if !restore.isEmpty {
            do { let n=try config.oneRecover(Set(restore.map(\.id))); result="已恢复 \(n) 个供应商，请核对授权状态" }
            catch { result="恢复未确认写入，请保留原文件并检查列表" }
        } else {
            let n=items.reduce(0) { $0 + (config.importInstanceJSON($1.json) == nil ? 0 : 1) }
            result=config.oneSaved() ? "已导入 \(n) 个 · 跳过 \(items.count-n) 个。请刷新核对授权。" : "未能确认写入，请保留原文件，勿重复导入。"
        }
        preview=false
    }
}
#endif
