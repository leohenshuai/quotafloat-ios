import SwiftUI

struct Profile: Codable, Identifiable, Hashable {
    let id: String
    let vendor: Vendor
    var title: String
    var visible = true
    var endpoint: String { vendor.endpoint }
    static func == (lhs: Profile,rhs: Profile) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
struct Options: Codable {
    var accounts = Vendor.allCases.map { Profile(id:$0.id,vendor:$0,title:$0.id) }
    var fixed = ""
    var interval = 5
    var minutes = 10
    var threshold = 10
    var style = 1
    var color = 0
    var countdown = true
    var accent: UIColor { [UIColor.systemMint,.systemBlue,.systemPurple,.systemGreen,.systemPink][color] }
    static let key = "QuotaOptions17"
    static func read() -> Options {
        guard let d = UserDefaults.standard.data(forKey:key), let o = try? JSONDecoder().decode(Self.self,from:d), (0...4).contains(o.color), (0...2).contains(o.style), o.interval > 0, o.minutes >= 5 else { return Options() }; return o
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d,forKey:Self.key) } }
    func line(_ m: Meter) -> String {
        let base = m.label + "  " + m.text
        if style == 0 { return base }
        guard countdown, let date = m.reset else { return m.line }
        let sec = date.timeIntervalSinceNow
        guard sec > 0 else { return base + " · 待刷新" }
        let n = Int(ceil(min(sec,315360000)/60))
        let time = n >= 1440 ? "\(n/1440)天\(n%1440/60)时" : "\(n/60)时\(n%60)分"
        return (style == 2 ? m.line : base) + " · " + time + "后"
    }
}
struct Preferences: View {
    @ObservedObject var board: Board
    @Environment(\.dismiss) var dismiss
    @State private var pending: Profile?
    @State private var problem = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("悬浮显示") {
                    Picker("布局",selection:$board.options.style) {
                        Text("极简").tag(0); Text("标准").tag(1); Text("详细").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("固定账号",selection:$board.options.fixed) {
                        Text("自动轮播").tag("")
                        ForEach(board.options.accounts.filter { $0.visible }) { p in Text(p.title).tag(p.id) }
                    }
                    Picker("轮播间隔",selection:$board.options.interval) {
                        ForEach([3,5,10,15,30,60],id:\.self) { n in Text("\(n) 秒").tag(n) }
                    }
                    Picker("查询间隔",selection:$board.options.minutes) {
                        ForEach([5,10,15,30,60],id:\.self) { n in Text("\(n) 分钟").tag(n) }
                    }
                    Toggle("显示重置倒计时",isOn:$board.options.countdown).disabled(board.options.style == 0)
                    Picker("进度条颜色",selection:$board.options.color) {
                        ForEach(0..<5,id:\.self) { i in Text(["薄荷","蓝色","紫色","绿色","粉色"][i]).tag(i) }
                    }
                    Stepper("橙色预警 ≤ \(board.options.threshold)%",value:$board.options.threshold,in:0...50,step:5)
                }
                Section("勾选显示 · 拖动排序 · 隐藏不停止查询") {
                    ForEach(board.options.accounts) { p in
                        HStack {
                            Button {
                                guard let i = board.options.accounts.firstIndex(of:p) else { return }
                                if board.options.fixed == p.id { board.options.fixed = "" }
                                board.options.accounts[i].visible.toggle()
                            } label: { Image(systemName:p.visible ? "checkmark.circle.fill" : "circle") }.buttonStyle(.borderless)
                            Text(p.title); Spacer()
                            if p.id != p.vendor.id {
                                Button(role:.destructive) { pending = p } label: { Image(systemName:"trash") }.buttonStyle(.borderless).disabled(board.busy)
                            }
                        }
                    }.onMove { board.options.accounts.move(fromOffsets:$0,toOffset:$1) }
                }.environment(\.editMode,.constant(.active))
                if !problem.isEmpty { Text(problem).foregroundColor(.orange) }
                Text("仅在系统允许运行时刷新。极简隐藏进度条，详细模式同时显示重置时间和倒计时。快照不联网更新。")
            }.navigationTitle("显示与刷新").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .confirmationDialog("移除该附加账号、密钥和本地快照？",isPresented:Binding(get:{pending != nil},set:{ if !$0 { pending = nil }}),presenting:pending) { p in
                Button("移除",role:.destructive) {
                    guard !board.busy, Vault.save(p,nil) else { problem = "无法删除，请稍后重试"; return }
                    BrowserSource.disable(p)
                    board.disconnect(p)
                    Feed.remove(p)
                    UserDefaults.standard.removeObject(forKey:Snapshot.key(p))
                    if board.options.fixed == p.id { board.options.fixed = "" }
                    board.options.accounts.removeAll { $0 == p }; board.clear(p)
                }
            }
        }
    }
}
