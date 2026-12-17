import SwiftUI

enum BrowserSource {
    static let ownerKey = "quota.safari.owner"
    static var owner:String? { UserDefaults.standard.string(forKey:ownerKey) }
    static func active(_ p:Profile) -> Bool { p.vendor == .codex && owner == p.id }
    static func enable(_ p:Profile,auto:Bool) throws {
        let b=SafariBridge.Binding(id:UUID(),auto:auto)
        try SafariBridge.write(b,"active.json")
        guard SafariBridge.binding?.id == b.id else { throw CocoaError(.fileWriteUnknown) }
        UserDefaults.standard.set(p.id,forKey:ownerKey)
        UserDefaults.standard.set(b.id.uuidString,forKey:"quota.safari.session")
    }
    static func disable(_ p:Profile) {
        guard active(p) else { return }
        if let root=SafariBridge.root {
            for name in ["active.json","usage.json"] { try? FileManager.default.removeItem(at:root.appendingPathComponent(name)) }
        }
        UserDefaults.standard.removeObject(forKey:ownerKey)
        UserDefaults.standard.removeObject(forKey:"quota.safari.session")
    }
}
struct SafariConnect:View {
    let v:Profile
    @ObservedObject var board:Board
    @Environment(\.openURL) private var openURL
    @State private var auto = false
    @State private var issue = ""
    var body:some View {
        Section("Google 登录 · Safari") {
            Text("先在系统设置 → Safari → 扩展中启用「余量窗读取器」，允许访问 chatgpt.com。请用 Safari 打开官网，登录后如回到首页，返回这里再点一次用量页。") .font(.caption)
            if BrowserSource.active(v) {
                Button("打开官方用量页") { openURL(WebQuota.page) }
                Text(board.errors[v] ?? board.rows[v]?.map(\.line).joined(separator:" · ") ?? "等待 Safari 同步")
                Button("停止 Safari 同步",role:.destructive) {
                    BrowserSource.disable(v); board.clear(v); Task { await board.refresh() }
                }
            } else if BrowserSource.owner != nil {
                Text("已有其他账号绑定 Safari，请先在原账号停止同步。")
            } else {
                Toggle("用量页在前台时每 10 分钟重载",isOn:$auto)
                Button("启用同步并打开官网") {
                    do {
                        try BrowserSource.enable(v,auto:auto)
                        board.clients.removeValue(forKey:v)?.suspendForSafari()
                        board.clear(v); board.readSafari(v); board.rebuild(); openURL(WebQuota.page)
                    } catch { issue = "共享容器不可用，请检查主应用与扩展的 App Group 签名。" }
                }.disabled(board.busy)
            }
            if !issue.isEmpty { Text(issue).foregroundColor(.orange) }
            Text("只绑定一个 Safari 账号。切换网页登录账号前请先停止同步。默认浏览器不是 Safari 时，请复制下方链接到 Safari。仅打开用量页时采集；离开后显示上次结果。") .font(.caption)
            Text(WebQuota.page.absoluteString).textSelection(.enabled).font(.caption)
        }
    }
}
