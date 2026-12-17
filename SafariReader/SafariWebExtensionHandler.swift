import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context:NSExtensionContext) {
        var reply:[String:Any] = ["status":"error"]
        defer {
            let response=NSExtensionItem()
            response.userInfo=[SFExtensionMessageKey:reply]
            context.completeRequest(returningItems:[response],completionHandler:nil)
        }
        guard SafariBridge.root != nil else { return }
        guard let b=SafariBridge.binding else { reply=["status":"off"]; return }
        guard let item=context.inputItems.first as? NSExtensionItem, let message=item.userInfo?[SFExtensionMessageKey] as? [String:Any] else { return }
        if message["type"] as? String == "reloadCheck" { reply=["auto":b.auto]; return }
        let now=Int(Date().timeIntervalSince1970)
        guard message["type"] as? String == "quota", let rows=message["windows"] as? [[String:Any]], (1...2).contains(rows.count),
              let data=try? JSONSerialization.data(withJSONObject:rows), let windows=try? JSONDecoder().decode([SafariBridge.Window].self,from:data), Set(windows.map(\.minutes)).count == windows.count, windows.allSatisfy({ $0.valid(now) }) else { return }
        do {
            try SafariBridge.write(SafariBridge.Report(id:b.id,captured:now,windows:windows),"usage.json")
            reply=["status":"ok","auto":b.auto]
        } catch { return }
    }
}
