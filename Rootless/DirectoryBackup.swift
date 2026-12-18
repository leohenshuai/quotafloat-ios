// Quota One: local provider directory only. No exported tokens or API keys.
#if os(iOS)
private enum OneDirectory {
    struct Index:Codable {
        let entries:[ProviderInstance]
        let container:String
    }
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.leohenshuai.quotaone.directory.v1",
         kSecAttrAccount as String:"catalog", kSecAttrSynchronizable as String:false]
    }
    static func read() throws -> Index? {
        var q=query; q[kSecReturnData as String]=true
        var result:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let raw=result as? Data else { throw CocoaError(.fileReadNoPermission) }
        return try JSONDecoder().decode(Index.self,from:raw)
    }
    static func write(_ index:Index) throws {
        let data=try JSONEncoder().encode(index)
        let attrs:[String:Any]=[kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly,kSecValueData as String:data]
        var status=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if status == errSecItemNotFound { status=SecItemAdd(query.merging(attrs){ _,v in v } as CFDictionary,nil) }
        guard status == errSecSuccess, try read()?.entries == index.entries else { throw CocoaError(.fileWriteUnknown) }
    }
}

@MainActor extension ProviderConfigStore {
    private var oneContainer:String {
        SHA256.hash(data:Data(fileURL.deletingLastPathComponent().path.utf8)).prefix(8).map { String(format:"%02x",$0) }.joined()
    }
    private func oneBackup(_ value:ProviderConfig) {
        guard loadDegradation == .none else { return }
        do {
            let prior = try OneDirectory.read()
            let gone = Set(value.deletedInstances.map(\.id))
            let ids = Set(value.instances.map(\.id))
            let extra = (prior?.entries ?? []).filter { !gone.contains($0.id) && !ids.contains($0.id) }
            let update = value.instances + extra
            if prior == nil && update.isEmpty { oneHealth = "暂无本机供应商备份"; return }
            let different = prior.map { $0.container != oneContainer } ?? false
            let marker = different && !extra.isEmpty ? prior!.container : oneContainer
            if update != prior?.entries || marker != prior?.container { try OneDirectory.write(.init(entries:update,container:marker)) }
            let hint = different && !extra.isEmpty ? " · 数据目录发生变化" : ""
            if !extra.isEmpty { oneHealth = "可找回 \(extra.count) 个供应商" + hint }
            else if !oneHealth.hasPrefix("数据库为空") { oneHealth = "本机已保护 \(update.count) 个供应商" }
        } catch { oneHealth = "目录备份不可读或写入失败，请解锁后重试并保留原导出文件" }
    }
    func oneRecoverable() throws -> [ProviderInstance] {
        guard oneReady, loadDegradation == .none else { throw CocoaError(.fileReadNoPermission) }
        let blocked = Set(config.instances.map(\.id)).union(config.deletedInstances.map(\.id))
        return (try OneDirectory.read()?.entries ?? []).filter { !blocked.contains($0.id) }
    }
    func oneRecover(_ selected:Set<String>) throws -> Int {
        let missing = try oneRecoverable().filter { selected.contains($0.id) }
        guard !missing.isEmpty else { return 0 }
        var copy = config
        copy.instances.append(contentsOf:missing)
        applyConfig(copy,orderReason:"quota-one-directory-recovery")
        guard oneSaved() else { throw CocoaError(.fileWriteUnknown) }
        return missing.count
    }
    func oneSaved() -> Bool {
        let disk=Self.loadGuarded(from:fileURL)
        return disk.degradation == .none && Set(disk.config.instances.map(\.id)) == Set(config.instances.map(\.id))
    }
}
#endif
