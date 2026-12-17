import Foundation
import Security

typealias Object = [String: Any]
struct Meter: Identifiable {
    let id = UUID()
    var label: String
    var text: String
    var percent: Int? = nil
    var reset: Date? = nil
    var line: String {
        label + "  " + text + (reset.map { "   ↻ " + $0.formatted(.dateTime.month(.twoDigits).day().hour().minute()) } ?? "")
    }
}
enum Vendor: String, Codable, CaseIterable, Identifiable {
    case codex = "Codex", claude = "Claude", deep = "DeepSeek", moon = "Moonshot", silicon = "硅基流动", router = "OpenRouter", custom = "自定义"
    var id: String { rawValue }
    var endpoint: String {
        switch self {
        case .codex: return ""
        case .claude: return ""
        case .deep: return "https://api.deepseek.com/user/balance"
        case .moon: return "https://api.moonshot.cn/v1/users/me/balance"
        case .silicon: return "https://api.siliconflow.cn/v1/user/info"
        case .router: return "https://openrouter.ai/api/v1/credits"
        case .custom: return ""
        }
    }
    func parse(_ j: Object, path: String = "") -> [Meter] {
        func n(_ x: Any?) -> Double? {
            guard let x = x, CFGetTypeID(x as CFTypeRef) != CFBooleanGetTypeID(), let y = Double(String(describing: x)), y.isFinite else { return nil }; return y
        }
        func cash(_ x: Double?, _ unit: String) -> [Meter] {
            guard let x = x, x.isFinite else { return [] }
            return [Meter(label: unit, text: String(format: "%.2f", x))]
        }
        let d = j["data"] as? Object ?? [:]
        switch self {
        case .deep: return (j["balance_infos"] as? [Object] ?? []).flatMap { cash(n($0["total_balance"]), $0["currency"] as? String ?? "余额") }
        case .moon: return cash(n(d["available_balance"]), "CNY")
        case .silicon: return cash(n(d["totalBalance"]), "CNY")
        case .router:
            guard let a = n(d["total_credits"]), let b = n(d["total_usage"]) else { return [] }
            return cash(a-b, "USD")
        case .custom:
            var x: Any? = j
            for k in path.split(separator: ".") { x = (x as? Object)?[String(k)] }
            return cash(n(x), "余额")
        case .claude, .codex:
            let c = self == .codex
            let obj = c ? (j["rate_limit"] as? Object ?? [:]) : j
            return (c ? ["primary_window", "secondary_window"] : ["five_hour", "seven_day"]).compactMap { key -> Meter? in
                guard let w = obj[key] as? Object, let used = n(w[c ? "used_percent" : "utilization"]), used >= 0 else { return nil }
                let left = Int(max(0,100-used).rounded(.down))
                var reset: Date?
                if let ts = n(w["reset_at"]), (1...4102444800).contains(ts) { reset = Date(timeIntervalSince1970: ts) }
                else if let delta = n(w["reset_after_seconds"]), (0...31536000).contains(delta) { reset = Date().addingTimeInterval(delta) }
                if let s = w["resets_at"] as? String {
                    let f = ISO8601DateFormatter(); reset = f.date(from:s)
                    f.formatOptions.insert(.withFractionalSeconds); reset = reset ?? f.date(from:s)
                }
                let hours = (w["limit_window_seconds"] as? Int).map { $0 / 3600 }
                let label = c ? (hours.map { $0 == 168 ? "7天" : "\($0)h" } ?? (key == "primary_window" ? "主额度" : "次额度")) : (key == "five_hour" ? "5h" : "7天")
                return Meter(label: label, text: "\(left)%", percent: left, reset: reset)
            }
        }
    }
}
struct Account: Codable {
    var token: String
    var url: String
    var path: String
    var account: String
}
enum Vault {
    static func base(_ v: Profile) -> Object {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"quota.float.v1",kSecAttrAccount as String:v.id]
    }
    static func read(_ v: Profile) -> Account? {
        var q = base(v); q[kSecReturnData as String] = true
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&r) == errSecSuccess, let data = r as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self,from:data)
    }
    static func save(_ v: Profile,_ a: Account?) -> Bool {
        var q = base(v)
        guard let a = a else { let s = SecItemDelete(q as CFDictionary); return s == errSecSuccess || s == errSecItemNotFound }
        guard let data = try? JSONEncoder().encode(a) else { return false }
        let attrs: Object = [kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let s = SecItemUpdate(q as CFDictionary,attrs as CFDictionary)
        if s != errSecItemNotFound { return s == errSecSuccess }
        q.merge(attrs) { _,b in b }; return SecItemAdd(q as CFDictionary,nil) == errSecSuccess
    }
}
final class Direct: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
