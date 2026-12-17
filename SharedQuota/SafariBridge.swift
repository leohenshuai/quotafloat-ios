import Foundation

enum SafariBridge {
    static let group = "group.com.leohenshuai.quotafloat"
    static var root: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group) }
    struct Binding: Codable {
        let id: UUID
        let auto: Bool
    }
    struct Window: Codable {
        let minutes: Int
        let left: Int
        let reset: Int?
        func valid(_ now:Int) -> Bool {
            guard [300,10080].contains(minutes), (0...100).contains(left) else { return false }
            guard let r = reset else { return true }
            return r > now && r <= now + minutes*60 + 180
        }
    }
    struct Report: Codable {
        let id: UUID
        let captured: Int
        let windows: [Window]
    }
    static func read<T:Decodable>(_ name:String) -> T? {
        guard let file = root?.appendingPathComponent(name), let data = try? Data(contentsOf:file), data.count < 4096 else { return nil }
        return try? JSONDecoder().decode(T.self,from:data)
    }
    static func write<T:Encodable>(_ value:T,_ name:String) throws {
        guard let file = root?.appendingPathComponent(name) else { throw CocoaError(.fileWriteNoPermission) }
        try JSONEncoder().encode(value).write(to:file,options:[.atomic,.completeFileProtection])
    }
    static var binding:Binding? { read("active.json") }
    static var report:Report? { read("usage.json") }
}
