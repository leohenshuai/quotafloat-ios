import SwiftUI

struct Snapshot: Codable {
    var short: Int?
    var week: Int?
    let date: Date
    var meters: [Meter] {
        [short.map { Meter(label:"5h",text:"\($0)%",percent:$0) },week.map { Meter(label:"7天",text:"\($0)%",percent:$0) }].compactMap { $0 }
    }
    static func key(_ v: Profile) -> String { "local.snapshot." + v.id }
    static func read(_ v: Profile) -> Snapshot? {
        guard let data = UserDefaults.standard.data(forKey:key(v)) else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    static func values(_ input: String) -> [Int] {
        let text = String(input.prefix(8000))
        guard let re = try? NSRegularExpression(pattern:#"(?<![0-9.,−-])([0-9]{1,3})\s*[%％]"#) else { return [] }
        return re.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { hit -> Int? in
            guard let r = Range(hit.range(at:1),in:text), let n = Int(text[r]), n <= 100 else { return nil }; return n
        }
    }
}
struct UsageImport: View {
    let v: Profile
    @ObservedObject var board: Board
    @Environment(\.dismiss) var dismiss
    @State private var pasted = ""
    @State private var short = ""
    @State private var week = ""
    @State private var used = false
    @State private var message = ""
    var body: some View {
        Section("官网用量 · 手动快照") {
            Link("在浏览器打开 \(v.title) 官方用量页",destination:URL(string:v.vendor == .codex ? "https://chatgpt.com/codex/settings/usage" : "https://claude.ai/settings/usage")!)
            Text("仅复制用量数字，不要粘贴登录信息。先选已用或剩余，再将识别到的数字分配到对应周期，或直接填写。") .font(.caption)
            TextField("粘贴用量文字（可选）",text:$pasted,axis:.vertical).lineLimit(1...3)
            Picker("原文含义",selection:$used) { Text("剩余").tag(false); Text("已用").tag(true) }.pickerStyle(.segmented)
            ForEach(Array(Set(Snapshot.values(pasted))).sorted(),id:\.self) { n in
                HStack { Text("\(n)%"); Spacer(); Button("填入 5h") { short = String(n) }; Button("填入 7天") { week = String(n) } }.buttonStyle(.borderless)
            }
            TextField("5 小时百分比（可空）",text:$short).keyboardType(.numberPad)
            TextField("每周百分比（可空）",text:$week).keyboardType(.numberPad)
            if let s = candidate {
                Text("剩余预览：" + s.meters.map(\.line).joined(separator:" · ")).foregroundColor(.mint)
            }
            Text("快照只存百分比和录入时间，不会自动更新。") .font(.caption)
            Button("确认并保存快照") {
                guard let s = candidate, let d = try? JSONEncoder().encode(s) else { return }
                UserDefaults.standard.set(d,forKey:Snapshot.key(v)); board.loadSnapshot(v); dismiss()
            }.disabled(candidate == nil || board.busy)
            if board.snapshots[v] != nil {
                Button("清除本地快照",role:.destructive) {
                    UserDefaults.standard.removeObject(forKey:Snapshot.key(v)); board.loadSnapshot(v); dismiss(); Task { await board.refresh() }
                }.disabled(board.busy)
            }
        }
    }
    var candidate: Snapshot? {
        func valid(_ x:String) -> Bool { x.isEmpty || (0...100).contains(Int(x) ?? -1) }
        guard valid(short),valid(week),!short.isEmpty || !week.isEmpty else { return nil }
        func convert(_ x:String) -> Int? { Int(x).map { used ? 100-$0 : $0 } }
        return Snapshot(short:convert(short),week:convert(week),date:Date())
    }
}
