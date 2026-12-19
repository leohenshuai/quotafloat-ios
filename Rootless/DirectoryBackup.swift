// Quota One: local provider directory only. No exported tokens or API keys.
#if os(iOS)
private enum OneDirectory {
    struct Index:Codable {
        let entries:[ProviderInstance]
        let container:String
        // Optional for backward compatibility with 0.5–0.9 catalogs.
        var deleted:[ProviderConfigTombstone]? = nil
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
        guard status == errSecSuccess, let readback = try read(), readback.entries == index.entries, readback.container == index.container, readback.deleted == index.deleted else { throw CocoaError(.fileWriteUnknown) }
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
            let tombstones = oneTombstones(value.deletedInstances + (prior?.deleted ?? []))
            let gone = Set(tombstones.map(\.id))
            let ids = Set(value.instances.map(\.id))
            let extra = (prior?.entries ?? []).filter { !gone.contains($0.id) && !ids.contains($0.id) }
            let update = value.instances.filter { !gone.contains($0.id) } + extra
            if prior == nil && update.isEmpty && tombstones.isEmpty { oneHealth = "暂无本机供应商备份"; return }
            let different = prior.map { $0.container != oneContainer } ?? false
            let marker = different && !extra.isEmpty ? prior!.container : oneContainer
            if update != prior?.entries || marker != prior?.container || tombstones != prior?.deleted { try OneDirectory.write(.init(entries:update,container:marker,deleted:tombstones)) }
            let hint = different && !extra.isEmpty ? " · 数据目录发生变化" : ""
            if !extra.isEmpty { oneHealth = "可找回 \(extra.count) 个供应商" + hint }
            else if !oneHealth.hasPrefix("数据库为空") { oneHealth = "本机已保护 \(update.count) 个供应商" }
        } catch { oneHealth = "目录备份不可读或写入失败，请解锁后重试并保留原导出文件" }
    }
    private func oneTombstones(_ rows:[ProviderConfigTombstone]) -> [ProviderConfigTombstone] {
        var latest=[String:ProviderConfigTombstone]()
        for row in rows where row.deletedAt > (latest[row.id]?.deletedAt ?? .distantPast) { latest[row.id]=row }
        return latest.values.sorted { $0.id < $1.id }
    }
    private func oneMergeCatalog(_ primary:ProviderConfig,seed:ProviderConfig) -> ProviderConfig {
        var merged=primary
        let backup:OneDirectory.Index?
        do { backup=try OneDirectory.read() } catch { backup=nil;oneHealth="保护目录暂不可读，保留本地配置" }
        merged.deletedInstances=oneTombstones(primary.deletedInstances + seed.deletedInstances + (backup?.deleted ?? []))
        let gone=Set(merged.deletedInstances.map(\.id))
        merged.instances.removeAll { gone.contains($0.id) }
        var ids=Set(merged.instances.map(\.id))
        for entry in seed.instances + (backup?.entries ?? []) where !gone.contains(entry.id) {
            if ids.insert(entry.id).inserted { merged.instances.append(entry) }
        }
        // Keep available model metadata for accounts recovered from the JSON seed.
        let deletedModels=Set((primary.deletedModelEntries+seed.deletedModelEntries).map(\.id))
        var models=Set(merged.modelEntries.map(\.id))
        merged.modelEntries.removeAll { gone.contains($0.providerInstanceId) }
        for entry in seed.modelEntries where ids.contains(entry.providerInstanceId) && !deletedModels.contains(entry.id) {
            if models.insert(entry.id).inserted { merged.modelEntries.append(entry) }
        }
        return merged
    }
    private func oneFinishLoad(seed:ProviderConfig) {
        guard loadDegradation == .none else { oneReady=false;oneHealth="配置未解锁或无法读取，暂不允许导入";return }
        let before=Set(config.instances.map(\.id))
        let merged=oneMergeCatalog(config,seed:seed)
        let added=Set(merged.instances.map(\.id)).subtracting(before).count
        if merged != config { config=merged }
        // Reconcile even when the UI is already populated: heal the JSON mirror
        // before permitting user edits. Never require a manual recovery tap.
        let disk=Self.loadGuarded(from:fileURL)
        if disk.degradation == .none && disk.config != config { save() }
        oneBackup(config)
        oneReady=true
        if added>0 && oneSaved() { oneHealth="已自动恢复 \(added) 个供应商 · 保留原账号 ID" }
        if !oneSaved() { oneHealth="目录已加载，但磁盘写入未确认，请保留导出文件" }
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
