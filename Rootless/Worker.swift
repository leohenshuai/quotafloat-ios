// Quota One — headless mode of the same signed executable, running as mobile.
// Stores only identifiers and host choices, never key/token duplicates in the plan.
#if os(iOS)
import Security
import Foundation
import SwiftUI
import Darwin

@main enum OneEntry {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--quota-worker" {
            OneWorker.shared.start()
            RunLoop.main.run()
        } else { QuotaOneApp.main() }
    }
}

private struct OneJob: Codable, Equatable {
    let slot:Int
    let id:String
    let host:String?
    let kind:String
    let oauth:Bool
}
private struct OnePlan: Codable, Equatable {
    let epoch:UUID
    let jobs:[OneJob]
    let every:Int
    let style:UInt64
}
private struct OneReport: Codable {
    let epoch:UUID
    let date:Date
    var ok:Int
    var auth:Int
    var retry:Int
    var cached:Int
}
private enum OneIPC {
    static let channel="com.leohenshuai.quota.hud.v2"
    static func query(_ name:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"com.leohenshuai.quotaone.jobs.v1",kSecAttrAccount as String:name,kSecAttrSynchronizable as String:false]
    }
    static func load<T:Decodable>(_ name:String,_ type:T.Type) -> T? {
        var q=query(name); q[kSecReturnData as String]=true
        var out:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&out)==errSecSuccess,let d=out as? Data else { return nil }
        return try? JSONDecoder().decode(type,from:d)
    }
    static func put<T:Encodable>(_ name:String,_ value:T) -> Bool {
        guard let d=try? JSONEncoder().encode(value) else { return false }
        let fields:[String:Any]=[kSecValueData as String:d,kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let q=query(name)
        let status=SecItemUpdate(q as CFDictionary,fields as CFDictionary)
        if status==errSecItemNotFound {return SecItemAdd(q.merging(fields){ _,v in v } as CFDictionary,nil)==errSecSuccess}
        return status==errSecSuccess
    }
    static var plan:OnePlan? { load("plan",OnePlan.self) }
    static func clear() -> Bool {
        let result=SecItemDelete(query("plan") as CFDictionary)
        guard result==errSecSuccess || result==errSecItemNotFound else {return false}
        SecItemDelete(query("status") as CFDictionary)
        notify_post(channel+".plan");return true
    }
}

@MainActor private final class OneBackground:ObservableObject {
    static let shared=OneBackground()
    @Published var enabled=UserDefaults.standard.bool(forKey:"one.worker.enabled")
    @Published var message=""
    private var heartbeat:Int32 = -1
    private var foreground:Int32 = -1
    private var active=false
    private var restoring=false
    private var hasSelection=false
    private init(){
        notify_register_check(OneIPC.channel+".beat",&heartbeat)
        notify_register_check(OneIPC.channel+".active",&foreground)
    }
    func phase(_ front:Bool) {
        active=front
        if foreground >= 0 { notify_set_state(foreground,front ? UInt64(Date().timeIntervalSince1970) : 0) }
        if front { inspect() } else { notify_post(OneIPC.channel+".plan") }
    }
    func toggle(_ value:Bool,_ hud:GlobalQuotaPublisher) {
        if !value && !OneIPC.clear() { message="无法停用：请解锁设备再试";return }
        enabled=value; UserDefaults.standard.set(value,forKey:"one.worker.enabled")
        message=value ? "请勾选需要后台查询的账号" : "已关闭后台查询"
        if !value { hasSelection=false }
        if value { sync(hud) }
    }
    func sync(_ hud:GlobalQuotaPublisher) {
        guard enabled,!restoring else { return }
        if active && foreground >= 0 {notify_set_state(foreground,UInt64(Date().timeIntervalSince1970))}
        let jobs=hud.chosen.keys.sorted().compactMap { slot -> OneJob? in
            guard let id=hud.chosen[slot],let p=ProviderConfigStore.shared.instance(for:id),p.isEnabled else { return nil }
            let d=QuotaStore.descriptor(for:p)
            guard GlobalQuotaPublisher.slot(QuotaVendorDetector.vendor(for:d)) == slot else { return nil }
            return OneJob(slot:slot,id:id,host:d.customHost,kind:d.providerKind.rawValue,oauth:d.isOAuth)
        }
        guard !jobs.isEmpty else { if hasSelection { stopped() };return }
        let old=OneIPC.plan
        if old?.jobs == jobs && old?.every == hud.workerMinutes && old?.style == hud.workerStyle { hasSelection=true;return }
        let p=OnePlan(epoch:UUID(),jobs:jobs,every:hud.workerMinutes,style:hud.workerStyle)
        guard OneIPC.put("plan",p),OneIPC.plan==p else { message="后台设置写入失败，请检查钥匙串";return }
        hasSelection=true;notify_post(OneIPC.channel+".plan");inspect()
    }
    func stopped(){
        guard enabled,!restoring else {return}
        if OneIPC.clear() { hasSelection=false;message="没有选中账号，后台查询暂停" } else {message="清除后台任务失败，请解锁后重试"}
    }
    func restore(_ hud:GlobalQuotaPublisher) {
        guard enabled,!restoring,!hasSelection,hud.chosen.isEmpty,ProviderConfigStore.shared.oneReady,let p=OneIPC.plan else { return }
        restoring=true
        for j in p.jobs {
            guard let instance=ProviderConfigStore.shared.instance(for:j.id),instance.isEnabled,
                  case .pools(let sid)=QuotaStore.shared.display(for:instance), GlobalQuotaPublisher.slot(sid.vendor)==j.slot else {continue}
            hud.select(j.id,sid,true)
        }
        restoring=false
        if hud.chosen.count==p.jobs.count { hasSelection=true;sync(hud) }
        if p.jobs.contains(where:{ ProviderConfigStore.shared.instance(for:$0.id)?.isEnabled != true }) { stopped();if !hud.chosen.isEmpty {sync(hud)} }
    }
    func inspect(){
        guard enabled else {return}
        var stamp:UInt64=0
        guard heartbeat>=0,notify_get_state(heartbeat,&stamp)==0,abs(Date().timeIntervalSince1970-Double(stamp))<155 else { message="未收到后台服务心跳，请检查越狱状态或重载服务";return }
        guard let p=OneIPC.plan else {message="服务在线 · 等待勾选账号";return}
        guard let r=OneIPC.load("status",OneReport.self),r.epoch==p.epoch else {message="服务在线 · 已选 \(p.jobs.count) 家，等待后台检查";return}
        message="服务在线 · \(r.date.formatted(date:.omitted,time:.shortened)) 成功 \(r.ok) · 授权待处理 \(r.auth) · 待重试 \(r.retry) · 缓存 \(r.cached)"
    }
}

private final class OneTransport:NSObject,QuotaHTTPTransport,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){ completionHandler(nil) }
    func get(_ url:URL,bearer:String,headers:[String:String]) async throws -> QuotaHTTPResponse {
        let hosts:Set<String>=["chatgpt.com","api.anthropic.com","api.kimi.com","api.kimi.ai","api.deepseek.com","api.moonshot.cn","api.moonshot.ai","api.siliconflow.cn","api.siliconflow.com","openrouter.ai","open.bigmodel.cn"]
        guard let host=url.host,hosts.contains(host),url.scheme=="https",url.port==nil,url.user==nil,url.password==nil else {throw URLError(.badURL)}
        let cfg=URLSessionConfiguration.ephemeral;cfg.urlCache=nil;cfg.httpCookieStorage=nil;cfg.httpShouldSetCookies=false;cfg.urlCredentialStorage=nil;cfg.timeoutIntervalForRequest=12;cfg.timeoutIntervalForResource=20
        let session=URLSession(configuration:cfg,delegate:self,delegateQueue:nil);defer{session.invalidateAndCancel()}
        var request=URLRequest(url:url)
        for (name,value) in headers {request.setValue(value,forHTTPHeaderField:name)}
        request.setValue("Bearer "+bearer,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse else {throw URLError(.badServerResponse)}
        var data=Data()
        for try await byte in bytes {guard data.count<1048576 else {throw URLError(.dataLengthExceedsMaximum)};data.append(byte)}
        var fields=[String:String]()
        for (k,v) in http.allHeaderFields {if let name=k as? String,let val=v as? String {fields[name.lowercased()]=val}}
        return QuotaHTTPResponse(status:http.statusCode,body:data,headers:fields)
    }
}

@MainActor private final class OneWorker {
    static let shared=OneWorker()
    private let name=OneIPC.channel
    private var beat:Int32 = -1, mask:Int32 = -1, style:Int32 = -1, active:Int32 = -1, lock:Int32 = -1
    private var rows=[Int:Int32](), listeners=[Int32]()
    private var epoch:UUID?
    private var due=[Int:Date](),backoff=[Int:Date](),failures=[Int:Int]()
    private var pending=false,busy=false,unlocked=false
    private var timer:Timer?
    private func check(_ key:String)->Int32 {
        var t:Int32 = -1
        return notify_register_check(key,&t)==0 ? t : -1
    }
    private func state(_ t:Int32)->UInt64? {
        var word:UInt64=0
        guard t>=0,notify_get_state(t,&word)==0 else{return nil};return word
    }
    private var foreground:Bool {
        guard let ts=state(active),ts>0 else{return false}
        return abs(Date().timeIntervalSince1970-Double(ts))<100
    }
    func start(){
        guard getuid() != 0 else {return}
        beat=check(name+".beat");active=check(name+".active");style=check(name+".style");mask=check(name)
        for i in 0..<8 {rows[i]=check(name+".row."+String(i))}
        lock=check("com.apple.springboard.lockstate")
        for event in [name+".plan",name+".close",name+".ping","com.apple.springboard.lockstate"] {
            var t:Int32 = -1
            if notify_register_dispatch(event,&t,.main,{ _ in
                Task { @MainActor in
                    let worker=OneWorker.shared
                    if event==worker.name+".close" {
                        _=OneIPC.clear();worker.epoch=nil
                        notify_set_state(worker.mask,0);notify_post(worker.name)
                    } else if event==worker.name+".ping" {worker.pulse()} else {worker.tick()}
                }
            })==0 {listeners.append(t)}
        }
        timer=Timer.scheduledTimer(withTimeInterval:60,repeats:true){ _ in Task { @MainActor in OneWorker.shared.tick() } }
        timer?.tolerance=6; tick()
    }
    private func pulse(){ if beat>=0 {notify_set_state(beat,UInt64(Date().timeIntervalSince1970))} }
    private func tick(){
        pulse()
        guard !busy else {pending=true;return}
        guard let plan=OneIPC.plan,!plan.jobs.isEmpty,plan.jobs.count<=8 else {epoch=nil;return}
        if epoch != plan.epoch {epoch=plan.epoch;due.removeAll();backoff.removeAll();failures.removeAll()}
        if let last=OneIPC.load("status",OneReport.self),last.epoch==plan.epoch,last.date.timeIntervalSinceNow > -45 { return }
        let wasLocked = !unlocked; unlocked = state(lock)==0
        guard !foreground else{return}
        let wake = wasLocked && unlocked
        let jobs=plan.jobs.filter { j in
            let now=Date()
            guard (0..<8).contains(j.slot), (backoff[j.slot] ?? .distantPast)<=now else{return false}
            if let t=rows[j.slot],let word=state(t),word != 0 {
                let age=(UInt64(now.timeIntervalSince1970/60) &- (word>>42)) & 0x3fffff
                if age < UInt64(unlocked ? min(10,max(5,plan.every)) : 15) {return false}
            }
            return wake || (due[j.slot] ?? .distantPast)<=now
        }
        guard !jobs.isEmpty else{return}
        busy=true
        Task { @MainActor in
            await self.query(jobs,plan)
            self.busy=false
            if self.pending {self.pending=false;self.tick()}
        }
    }
    private func query(_ jobs:[OneJob],_ plan:OnePlan) async {
        var report=OneReport(epoch:plan.epoch,date:Date(),ok:0,auth:0,retry:0,cached:0)
        let allowed=plan.jobs.reduce(UInt64(0)) { $0 | (UInt64(1)<<$1.slot) }
        var bits=(state(mask) ?? 0) & allowed
        for j in jobs {
            pulse()
            guard !foreground,OneIPC.plan?.epoch==plan.epoch,let t=rows[j.slot],t>=0 else{return}
            do {
                let word=try await read(j)
                guard !foreground,OneIPC.plan?.epoch==plan.epoch else{return}
                guard word != 0,notify_set_state(t,word)==0 else { throw URLError(.cannotParseResponse) }
                bits |= UInt64(1)<<j.slot;report.ok+=1
                due[j.slot]=Date().addingTimeInterval(Double((unlocked ? min(10,max(5,plan.every)) : 15)*60))
                failures[j.slot]=0;backoff[j.slot]=nil
            } catch {
                let http=error as? QuotaFetchError
                let auth=(error as? URLError)?.code == .userAuthenticationRequired || http?.httpStatus==401 || http?.httpStatus==403
                let n=min(5,(failures[j.slot] ?? 0)+1);failures[j.slot]=n
                let seconds=auth ? 900 : min(1800,60*(1<<n))
                let floor=Date().addingTimeInterval(Double(unlocked ? seconds : max(900,seconds)))
                backoff[j.slot]=max(floor,http?.retryAfter ?? .distantPast)
                if auth {report.auth+=1;bits &= ~(UInt64(1)<<j.slot)} else {report.retry+=1}
            }
        }
        guard !foreground,OneIPC.plan?.epoch==plan.epoch else{return}
        report.cached=max(0,bits.nonzeroBitCount-report.ok)
        if style>=0 {notify_set_state(style,plan.style | (UInt64(1)<<54))}
        if mask>=0 {notify_set_state(mask,bits);notify_post(name)}
        _=OneIPC.put("status",report);pulse()
    }
    private func read(_ j:OneJob) async throws -> UInt64 {
        guard let kind=QuotaInstanceDescriptor.ProviderKind(rawValue:j.kind),UUID(uuidString:j.id) != nil else {throw URLError(.badURL)}
        let d=QuotaInstanceDescriptor(instanceId:j.id,label:"",providerKind:kind,isOAuth:j.oauth,isEnabled:true,customBaseURL:j.host.map { "https://"+$0 })
        let adapter=QuotaAdapterRegistry.adapter(for:d)
        guard GlobalQuotaPublisher.slot(adapter.vendor)==j.slot else {throw URLError(.badURL)}
        let sid=QuotaSubjectID(vendor:adapter.vendor,accountKey:"worker")
        var key:String?,headers=[String:String]()
        // Reuse only the app's own unexpired session. No refresh token rotation in this process.
        switch adapter.vendor {
        case .codexSubscription:
            if let s=ProviderKeychainHelper.loadOAuthToken(instanceId:j.id,as:CodexTokenStorage.self), (s.expireDate ?? .distantFuture)>Date() {
                key=s.accessToken
                if let account=s.accountId {headers["ChatGPT-Account-Id"]=account}
            }
        case .claudeSubscription:
            if let s=ProviderKeychainHelper.loadOAuthToken(instanceId:j.id,as:ClaudeTokenStorage.self), (s.expireDate ?? .distantFuture)>Date() {key=s.accessToken}
        default:
            key=ProviderKeychainHelper.loadAPIKey(instanceId:j.id,caller:"quota-one-worker")
        }
        guard let key=key,!key.isEmpty else {throw URLError(.userAuthenticationRequired)}
        let ctx=QuotaFetchContext(descriptor:d,subjectId:sid,credential:key,transport:OneTransport(),now:Date(),extraHeaders:headers,relayKindHint:nil)
        let result=try await adapter.fetch(ctx)
        return GlobalQuotaPublisher.encodeRows(result.snapshot.pools,sid,j.slot)
    }
}
#endif
