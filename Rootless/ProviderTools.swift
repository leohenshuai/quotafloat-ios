#if os(iOS)
import UniformTypeIdentifiers

private struct OneImportItem {
    let json:String
    let summary:String
}
@MainActor private struct OneProviderTools: View {
    @ObservedObject var config:ProviderConfigStore
    @State private var picking = false
    @State private var items = [OneImportItem]()
    @State private var restore = [ProviderInstance]()
    @State private var preview = false
    @State private var result = ""
    @State private var working = false
    var body:some View {
        Group {
            Button { picking = true } label: { Label("导入 Minis 供应商 JSON",systemImage:"square.and.arrow.down") }
                .disabled(!config.oneReady || working)
                .fileImporter(isPresented:$picking,allowedContentTypes:[.json],allowsMultipleSelection:true) { files in
                    do {
                        let urls = try files.get()
                        if !urls.isEmpty { prepare(urls) }
                    } catch { result = "未能选取文件，请重试" }
                }
            DisclosureGroup("供应商保护与恢复") {
                Text(config.oneHealth).font(.caption)
                Text("仅在本机保存供应商目录和原始 ID，不另存密钥。若原凭据丢失仍须重新授权。") .font(.caption).foregroundColor(.secondary)
                Button("查找缺失的供应商") { recover() }.disabled(!config.oneReady || working)
            }
            if working { ProgressView("正在读取文件…") }
            if !result.isEmpty { Text(result).font(.footnote) }
        }
        .sheet(isPresented:$preview,onDismiss:{ items=[];restore=[] }) {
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
    private func prepare(_ urls:[URL]) {
        guard urls.count<=30 else { result="每次最多选 30 个文件";return }
        result=""; working=true
        Task {
            let list=await Task.detached(priority:.userInitiated) { () -> [OneImportItem]? in
                var batch=[OneImportItem](),total=0
                for url in urls {
                    let access=url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let h=try? FileHandle(forReadingFrom:url) else { return nil }
                    defer { try? h.close() }
                    guard let data=try? h.read(upToCount:8_388_609), data.count<=8_388_608 else { return nil }
                    total+=data.count;guard total<=16_777_216 else { return nil }
                    let bytes=data.starts(with:[239,187,191]) ? Data(data.dropFirst(3)) : data
                    guard let object=try? JSONSerialization.jsonObject(with:bytes) else { return nil }
                    typealias Row=[String:Any]
                    let rows:[Row]
                    if let row=object as? Row { rows=[row] } else if let a=object as? [Row] { rows=a } else { return nil }
                    guard !rows.isEmpty, rows.count+batch.count<=100 else { return nil }
                    for row in rows {
                        guard let type=row["providerType"] as? String, let label=row["label"] as? String,
                              !label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                              let raw=try? JSONSerialization.data(withJSONObject:row),let json=String(data:raw,encoding:.utf8) else {return nil}
                        var host="默认地址"
                        if let s=row["customBaseURL"] as? String,!s.isEmpty {
                            guard let u=URL(string:s),let domain=u.host,u.scheme=="https",u.user==nil,u.password==nil else {return nil}
                            host=domain
                        }
                        batch.append(OneImportItem(json:json,summary:label+" · "+type+"\n"+host))
                    }
                }
                return batch
            }.value
            working=false
            guard let list=list,!list.isEmpty else { result="未导入。请检查文件已下载、为 Minis 供应商 JSON、单份不超过 8 MB、自定义地址使用 HTTPS。";return }
            items=list;restore=[];preview=true
        }
    }
    private func recover() {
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
