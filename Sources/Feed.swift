import SwiftUI
import UniformTypeIdentifiers

struct Feed: Decodable {
    struct Window: Decodable { let minutes: Int; let left: Int; let reset: Int }
    let captured: Int
    let source: String
    let windows: [Window]
    var date: Date { Date(timeIntervalSince1970:Double(captured)) }
    static func key(_ p: Profile) -> String { "quota.folder." + p.id }
    static func filename(_ p: Profile) -> String { p.vendor.id.lowercased()+".json" }
    static func saved(_ p: Profile) -> Data? { UserDefaults.standard.data(forKey:key(p)) }
    static func remove(_ p: Profile) { UserDefaults.standard.removeObject(forKey:key(p)) }
    static func read(_ p: Profile, bookmark: Data) throws -> Feed {
        var stale = false
        let folder = try URL(resolvingBookmarkData:bookmark,options:[.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale, folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        defer { folder.stopAccessingSecurityScopedResource() }
        let file = folder.appendingPathComponent(filename(p))
        let attr = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard attr.isRegularFile == true, attr.isSymbolicLink != true, (attr.fileSize ?? 99999) <= 8192 else { throw CocoaError(.fileReadCorruptFile) }
        let h = try FileHandle(forReadingFrom:file); defer { try? h.close() }
        let data = try h.read(upToCount:8193) ?? Data()
        let f = try JSONDecoder().decode(Feed.self,from:data)
        guard data.count <= 8192, f.source == p.vendor.id.lowercased(), f.captured > 0, f.date.timeIntervalSinceNow <= 60, (1...2).contains(f.windows.count), Set(f.windows.map(\.minutes)).count == f.windows.count,
              f.windows.allSatisfy({ [300,10080].contains($0.minutes) && (0...100).contains($0.left) && $0.reset > f.captured && Double($0.reset) <= Double(f.captured)+2764800 }) else { throw CocoaError(.fileReadCorruptFile) }
        return f
    }
    var meters: [Meter] {
        windows.sorted { $0.minutes < $1.minutes }.compactMap { w in
            let reset = Date(timeIntervalSince1970:Double(w.reset))
            guard reset > Date() else { return nil }
            return Meter(label:w.minutes == 300 ? "5h" : "7天",text:"\(w.left)%",percent:w.left,reset:reset)
        }
    }
}
struct FeedEditor: View {
    let v: Profile
    @ObservedObject var board: Board
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var message = ""
    var body: some View {
        Section("电脑同步 · 可选") {
            Text("选择只含 \(Feed.filename(v)) 的专用文件夹。由电脑官方客户端配合导出脚本更新，超过 30 分钟标为过期。不同账号请分文件夹。") .font(.caption)
            Button(Feed.saved(v) == nil ? "选择同步文件夹" : "重新选择文件夹") { picking = true }.disabled(board.busy)
            if Feed.saved(v) != nil {
                Button("断开同步，恢复手动快照",role:.destructive) { Feed.remove(v); board.loadSnapshot(v); dismiss() }.disabled(board.busy)
            }
            if !message.isEmpty { Text(message).foregroundColor(.orange) }
        }.fileImporter(isPresented:$picking,allowedContentTypes:[.folder]) { result in
            do {
                let url = try result.get()
                guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
                defer { url.stopAccessingSecurityScopedResource() }
                let data = try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
                Task { @MainActor in
                    do {
                        let f = try await Task.detached { try Feed.read(v,bookmark:data) }.value
                        guard board.options.accounts.contains(v), !board.busy else { message = "请等待刷新结束"; return }
                        UserDefaults.standard.set(data,forKey:Feed.key(v)); board.apply(f,to:v); board.rebuild(); dismiss()
                    } catch { message = "请确认文件已下载、平台匹配且格式有效" }
                }
            } catch { message = "请选择可读取的专用文件夹" }
        }
    }
}
