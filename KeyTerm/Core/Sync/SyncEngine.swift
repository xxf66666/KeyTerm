//
//  SyncEngine.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// SyncEngine — iCloud 同步引擎（核心协调器）
//
// 职责：
//   1. 协调本地 GRDB 数据库与 CloudKit 私有数据库之间的双向同步
//   2. 管理同步生命周期：启用/禁用、全量同步、增量拉取/推送
//   3. 通过防抖机制（debounce）合并频繁的本地变更，减少网络请求
//   4. 处理冲突解决（委托给 ConflictResolver）、错误重试、批量分片
//   5. 维护同步状态（SyncStatus）供 UI 层观察
//
// 同步模型：
//   - 推拉模型（Push-Pull）：本地变更 → 推送到 CloudKit；远端变更 → 拉取到本地
//   - Change Token：利用 CKServerChangeToken 实现增量拉取，避免全量下载
//   - 防抖（Debounce）：本地写入后延迟 2 秒再推送，防止高频写入导致大量网络请求
//   - 冲突解决：推送失败时（serverRecordChanged），使用 last-writer-wins 策略
//
// 线程要求：
//   - 标记 @MainActor，所有属性变更在主线程，保证 UI 观察安全
//   - 通过 async/await 在后台执行网络操作，回调自动回到主线程
//
// 关联组件：
//   - CloudKitManager：底层 CloudKit 操作（Zone、Subscription、Record CRUD）
//   - RecordConverter：CKRecord 与本地模型之间的转换
//   - ConflictResolver：冲突解决策略
//   - AppDatabase：本地 GRDB 数据库
// ============================================================================

import CloudKit
import Foundation
import GRDB

/// iCloud 同步引擎，负责协调本地数据库与 CloudKit 之间的双向数据同步。
///
/// 采用推拉模型（Push-Pull）：
/// - **推送（Push）**：本地数据变更后，通过防抖机制延迟推送到 CloudKit
/// - **拉取（Pull）**：利用 CKServerChangeToken 进行增量拉取，仅获取上次同步后的变更
///
/// 使用 `@Observable` 宏使 UI 可以直接观察同步状态变化。
/// 标记 `@MainActor` 确保所有状态变更在主线程执行，保证 SwiftUI 绑定安全。
///
/// - Note: 通过 `SyncEngine.shared` 单例访问，全局唯一实例
@Observable
@MainActor
final class SyncEngine {
    /// 全局单例实例
    static let shared = SyncEngine()

    /// 当前同步状态，UI 层可观察此属性显示同步指示器
    private(set) var status: SyncStatus = .disabled
    /// 上次成功同步的时间，持久化到 UserDefaults
    private(set) var lastSyncDate: Date?
    /// 待同步的本地变更数量，用于在 UI 上显示未同步指示
    private(set) var pendingChangeCount: Int = 0
    /// 最近一次同步错误的友好提示信息，供 UI 显示
    var lastError: String?

    /// CloudKit 底层操作管理器，负责 Zone/Subscription/Record 的 CRUD
    private let cloudKit = CloudKitManager()
    /// CKRecord 与本地模型之间的双向转换器
    private let converter: RecordConverter
    /// 冲突解决器，处理推送时的 serverRecordChanged 错误
    private let conflictResolver = ConflictResolver()
    /// 本地 GRDB 数据库实例
    private let database = AppDatabase.shared
    /// 防抖推送任务，用于合并短时间内的多次本地变更为一次推送
    private var pushDebounceTask: Task<Void, Never>?

    /// 私有初始化，确保单例模式
    private init() {
        self.converter = RecordConverter(zoneID: cloudKit.zoneID)
        // 从 UserDefaults 恢复上次同步时间
        self.lastSyncDate = UserDefaults.standard.object(forKey: Constants.Auth.lastSyncDateKey) as? Date
    }

    // MARK: - 启用与禁用

    /// 启用 iCloud 同步。
    ///
    /// 执行流程：
    /// 1. 将状态设置为 `.idle`，清除之前的错误
    /// 2. 在 CloudKit 中创建自定义 Zone（如果不存在）
    /// 3. 创建 Zone 变更订阅（用于接收远程推送通知，失败不影响同步）
    /// 4. 执行一次全量同步（先拉取远端变更，再推送本地变更）
    ///
    /// - Note: Zone 创建失败会导致同步启用失败并进入 `.error` 状态；
    ///         Subscription 创建失败是非致命的，仅影响推送通知触发的即时同步
    func enable() async {
        status = .idle
        lastError = nil

        // 步骤 1：创建自定义 Zone（必须成功，否则无法同步）
        do {
            try await cloudKit.createZoneIfNeeded()
        } catch {
            let message = Self.friendlyErrorMessage(error)
            lastError = message
            status = .error
            print("[KeyTerm Sync] Failed to create zone: \(error)")
            return
        }

        // 步骤 2：创建订阅（非致命，推送通知是可选的增强功能）
        do {
            try await cloudKit.createSubscriptionIfNeeded()
        } catch {
            print("[KeyTerm Sync] Failed to create subscription (non-fatal): \(error)")
        }

        // 步骤 3：执行全量同步
        await fullSync()
    }

    /// 禁用 iCloud 同步。
    ///
    /// 执行流程：
    /// 1. 取消正在进行的防抖推送任务
    /// 2. 将状态设为 `.disabled`
    /// 3. 清除本地保存的 Change Token 和上次同步时间
    ///
    /// - Note: 禁用同步不会删除本地数据或云端数据，仅停止同步行为
    func disable() async {
        // 取消未完成的防抖推送任务
        pushDebounceTask?.cancel()
        pushDebounceTask = nil
        status = .disabled
        // 清除 Change Token，下次启用时将全量拉取
        cloudKit.saveChangeToken(nil)
        lastSyncDate = nil
        UserDefaults.standard.removeObject(forKey: Constants.Auth.lastSyncDateKey)
    }

    // MARK: - 全量同步

    /// 执行一次完整的同步操作（先拉后推）。
    ///
    /// 流程：
    /// 1. 拉取远端变更（基于 Change Token 的增量拉取）
    /// 2. 推送本地未同步的变更
    /// 3. 更新同步时间和待同步计数
    ///
    /// - Note: 当同步已禁用时调用此方法会直接返回
    func fullSync() async {
        guard status != .disabled else { return }
        status = .syncing
        lastError = nil

        do {
            // 先拉取远端变更，确保本地数据是最新的
            try await pullRemoteChanges()
            // 再推送本地变更，避免推送过时数据
            try await pushLocalChanges()
            updateLastSyncDate()
            updatePendingCount()
            status = .idle
        } catch {
            handleSyncError(error)
        }
    }

    // MARK: - 拉取远端变更

    /// 从 CloudKit 拉取自上次同步以来的远端变更。
    ///
    /// 利用 CKServerChangeToken 实现增量拉取：
    /// - 首次同步时 token 为 nil，会拉取 Zone 内所有记录
    /// - 后续同步仅拉取 token 之后的变更和删除
    ///
    /// 流程：
    /// 1. 加载本地保存的 Change Token
    /// 2. 调用 CloudKit fetchChanges 获取变更记录和删除记录
    /// 3. 逐条应用变更到本地数据库（upsert）
    /// 4. 逐条应用删除操作
    /// 5. 保存新的 Change Token 到本地
    ///
    /// - Throws: CloudKit 网络错误或数据库写入错误
    func pullRemoteChanges() async throws {
        // 加载上次保存的 Change Token（首次为 nil）
        let token = cloudKit.loadChangeToken()
        // 增量拉取：获取 token 之后的所有变更和删除
        let (changed, deleted, newToken) = try await cloudKit.fetchChanges(since: token)

        // 将变更的记录逐条写入本地数据库（插入或更新）
        for record in changed {
            try applyRemoteChange(record)
        }

        // 将删除的记录从本地数据库中移除
        for (recordID, _) in deleted {
            try applyRemoteDelete(recordID)
        }

        // 保存新的 Change Token，下次拉取从这个位置继续
        if let newToken = newToken {
            cloudKit.saveChangeToken(newToken)
        }
    }

    // MARK: - 推送本地变更

    /// 将本地未同步的变更推送到 CloudKit。
    ///
    /// 流程：
    /// 1. 从 syncChangeLog 表读取所有未同步的变更记录
    /// 2. 按 recordId 去重，保留每条记录的最新变更（相同记录的多次修改只推送最终状态）
    /// 3. 对 insert/update 类型：构建 CKRecord 并推送
    /// 4. 对 delete 类型：构建 CKRecord.ID 并删除
    /// 5. 推送成功后更新本地的 systemFields（保存服务端返回的 change tag）
    /// 6. 标记所有已处理的 changeLog 条目为已同步
    ///
    /// - Throws: CloudKit 网络错误或数据库读写错误
    func pushLocalChanges() async throws {
        // 从变更日志表获取所有待同步的变更
        let changes = try database.getUnsyncedChanges()
        guard !changes.isEmpty else { return }

        var processedIds: [Int64] = []

        // 去重处理：每个 recordId 只保留最新的变更操作
        // 变更按 id ASC 排序，后出现的条目覆盖前面的（最终一致性）
        var latestChange: [String: (recordType: String, recordId: String, changeType: String)] = [:]
        for change in changes {
            latestChange[change.recordId] = (change.recordType, change.recordId, change.changeType)
            processedIds.append(change.id)
        }

        var recordsToSave: [CKRecord] = []
        var recordIDsToDelete: [CKRecord.ID] = []

        // 根据变更类型分别构建保存列表和删除列表
        for (_, change) in latestChange {
            switch change.changeType {
            case "insert", "update":
                // 从本地数据库读取最新数据，构建 CKRecord
                if let record = try buildCKRecord(recordType: change.recordType, recordId: change.recordId) {
                    recordsToSave.append(record)
                }
            case "delete":
                // 构建要删除的 CKRecord.ID
                let recordID = CKRecord.ID(recordName: change.recordId, zoneID: cloudKit.zoneID)
                recordIDsToDelete.append(recordID)
            default:
                break
            }
        }

        // 推送保存操作（含冲突重试和批量分片逻辑）
        if !recordsToSave.isEmpty {
            let savedRecords = try await pushWithRetry(records: recordsToSave)
            // 更新本地记录的 systemFields（包含 change tag，用于下次推送时的冲突检测）
            for record in savedRecords {
                try updateSystemFields(record)
            }
        }

        // 推送删除操作
        if !recordIDsToDelete.isEmpty {
            try await cloudKit.deleteRecords(recordIDsToDelete)
        }

        // 标记所有已处理的变更日志为已同步，防止重复推送
        try database.markChangesSynced(ids: processedIds)
    }

    // MARK: - 防抖推送

    /// 调度一次延迟推送（本地数据变更时调用）。
    ///
    /// 防抖机制（Debounce）：
    /// - 每次调用会取消之前的延迟任务，重新开始 2 秒倒计时
    /// - 如果 2 秒内没有新的变更，才执行实际的推送操作
    /// - 这样可以将短时间内的多次写入合并为一次网络请求
    ///
    /// 例如：用户在 1 秒内连续编辑 3 次 Host，只会触发 1 次推送
    ///
    /// - Note: 同步禁用时调用此方法不会产生任何效果
    func schedulePush() {
        guard status != .disabled else { return }
        // 取消之前的防抖任务
        pushDebounceTask?.cancel()
        // 创建新的延迟 2 秒的推送任务
        pushDebounceTask = Task {
            try? await Task.sleep(for: .seconds(2))
            // 如果在等待期间被取消（有新变更触发了新的 schedulePush），则不执行
            guard !Task.isCancelled else { return }
            do {
                try await pushLocalChanges()
                updateLastSyncDate()
                updatePendingCount()
            } catch {
                handleSyncError(error)
            }
        }
    }

    // MARK: - 远程通知触发同步

    /// 处理来自 CloudKit 的远程推送通知。
    ///
    /// 当其他设备推送了变更到 CloudKit 后，系统会通过推送通知告知本设备。
    /// 收到通知后立即执行增量拉取，获取最新的远端变更。
    ///
    /// - Note: 此方法由 `AppDelegate` 的 `didReceiveRemoteNotification` 触发
    func handleRemoteNotification() async {
        guard status != .disabled else { return }
        do {
            try await pullRemoteChanges()
            updateLastSyncDate()
        } catch {
            handleSyncError(error)
        }
    }

    // MARK: - 全量拉取（从云端完整下载）

    /// 从 CloudKit 全量拉取所有记录并写入本地数据库。
    ///
    /// 与 `pullRemoteChanges()` 的区别：
    /// - 此方法传入 nil token，强制获取 Zone 内所有记录
    /// - 拉取完成后清空 syncChangeLog，防止将刚拉取的数据重新推送回云端
    /// - 通常用于"从云端恢复数据"或"以云端数据为准"的场景
    ///
    /// - Throws: CloudKit 网络错误或数据库写入错误
    func pullAllFromCloud() async throws {
        status = .syncing
        lastError = nil

        do {
            // 传入 nil token 强制全量拉取（不需要 queryable 索引）
            let (changed, _, newToken) = try await cloudKit.fetchChanges(since: nil)
            print("[KeyTerm Sync] Fetched \(changed.count) records from cloud")

            // 逐条写入本地数据库
            for record in changed {
                try applyRemoteChange(record)
            }

            // 保存新的 Change Token
            if let newToken {
                cloudKit.saveChangeToken(newToken)
            }

            // 清空变更日志，避免将刚拉取的数据当作本地变更推送回云端
            try database.write { db in
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }

            updateLastSyncDate()
            updatePendingCount()
            status = .idle
        } catch {
            status = .error
            lastError = String(localized: "Failed to download cloud data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to pull all from cloud: \(error)")
            throw error
        }
    }

    // MARK: - 清除本地数据

    /// 删除所有本地数据（Identity 除外，因其包含设备相关的安全书签）。
    ///
    /// 清除范围：host、hostGroup、hostTag、snippet、sessionRecording、sftpTransfer、syncChangeLog
    /// 保留范围：Identity（包含设备相关的 security-scoped bookmark，不可跨设备迁移）
    ///
    /// - Note: 此操作不影响云端数据，通常与 `pullAllFromCloud()` 配合使用
    /// - Throws: 数据库写入错误
    func clearLocalData() async throws {
        status = .syncing
        lastError = nil

        do {
            let recordingPaths = try database.read { db in
                try SessionRecordingRecord
                    .fetchAll(db)
                    .map { $0.filePath }
            }

            for path in recordingPaths {
                try? FileManager.default.removeItem(atPath: path)
            }

            try database.write { db in
                try db.execute(sql: "DELETE FROM host")
                try db.execute(sql: "DELETE FROM hostGroup")
                try db.execute(sql: "DELETE FROM hostTag")
                // Identity 是设备相关的（security-scoped bookmark），予以保留
                try db.execute(sql: "DELETE FROM snippet")
                try db.execute(sql: "DELETE FROM sessionRecording")
                try db.execute(sql: "DELETE FROM sftpTransfer")
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }
            // 清除 Change Token，下次拉取将全量获取
            cloudKit.saveChangeToken(nil)
            updatePendingCount()
            status = .idle
            print("[KeyTerm Sync] Local data cleared")
        } catch {
            status = .error
            lastError = String(localized: "Failed to clear local data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to clear local data: \(error)")
            throw error
        }
    }

    // MARK: - 清除云端数据

    /// 通过删除并重建 Zone 来清除 CloudKit 上的所有数据。
    ///
    /// 流程：
    /// 1. 删除整个自定义 Zone（连同其中所有记录一并删除）
    /// 2. 重新创建空的 Zone（为后续同步做准备）
    /// 3. 清除本地 Change Token
    /// 4. 重置本地记录的同步元数据（ckRecordSystemFields 和 syncStatus），使其可被重新推送
    /// 5. 清空变更日志
    ///
    /// - Note: 此操作不删除本地数据，仅清除云端副本并重置同步状态
    /// - Throws: CloudKit 网络错误或数据库写入错误
    func clearCloudData() async throws {
        let previousStatus = status
        status = .syncing
        lastError = nil

        do {
            // 删除整个 Zone（Zone 内的所有 CKRecord 会一并被删除）
            try await cloudKit.deleteZone()
            // 重新创建空 Zone，为后续同步做准备
            try await cloudKit.createZoneIfNeeded()
            // 清除 Change Token（Zone 已重建，旧 token 无效）
            cloudKit.saveChangeToken(nil)

            // 重置本地同步元数据，使所有记录可以被重新推送到新 Zone
            // Identity 是设备相关的，不参与同步
            try database.write { db in
                let tables = ["host", "hostGroup", "hostTag", "snippet"]
                for table in tables {
                    try db.execute(sql: "UPDATE \(table) SET ckRecordSystemFields = NULL, syncStatus = 'pending'")
                }
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }

            updatePendingCount()
            // 恢复操作前的状态（而不是强制设为 idle）
            status = previousStatus
            print("[KeyTerm Sync] Cloud data cleared")
        } catch {
            status = .error
            lastError = String(localized: "Failed to clear cloud data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to clear cloud data: \(error)")
            throw error
        }
    }

    // MARK: - 私有方法：应用远端变更

    /// 将一条远端 CKRecord 变更应用到本地数据库。
    ///
    /// 根据 recordType 分发到对应的本地模型进行 upsert（插入或更新）：
    /// - KTHost → HostRecord
    /// - KTHostGroup → HostGroupRecord
    /// - KTHostTag → HostTagRecord
    /// - KTSnippet → SnippetRecord
    /// - KTIdentity → 跳过（Identity 包含设备相关的 security-scoped bookmark，不跨设备同步）
    ///
    /// 每条记录写入时会同时保存：
    /// - ckRecordSystemFields：CKRecord 的系统字段归档数据（包含 change tag）
    /// - syncStatus：标记为 "synced"
    /// - localModifiedAt：使用服务端的 modificationDate
    /// - isDeleted：重置为 false（如果之前被软删除）
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Throws: 数据库写入错误
    private func applyRemoteChange(_ record: CKRecord) throws {
        // 归档 CKRecord 的系统字段（recordID、change tag 等），用于后续推送时恢复
        let systemFieldsData = converter.archiveSystemFields(of: record)

        switch record.recordType {
        case "KTHost":
            let host = converter.toHost(from: record)
            try database.write { db in
                var hostRecord = HostRecord(from: host)
                hostRecord.ckRecordSystemFields = systemFieldsData
                hostRecord.syncStatus = "synced"
                hostRecord.localModifiedAt = record.modificationDate
                hostRecord.isDeleted = false
                try hostRecord.save(db)
            }

        case "KTHostGroup":
            let group = converter.toHostGroup(from: record)
            try database.write { db in
                var groupRecord = HostGroupRecord(from: group)
                groupRecord.ckRecordSystemFields = systemFieldsData
                groupRecord.syncStatus = "synced"
                groupRecord.localModifiedAt = record.modificationDate
                groupRecord.isDeleted = false
                try groupRecord.save(db)
            }

        case "KTHostTag":
            let tag = converter.toHostTag(from: record)
            try database.write { db in
                var tagRecord = HostTagRecord(from: tag)
                tagRecord.ckRecordSystemFields = systemFieldsData
                tagRecord.syncStatus = "synced"
                tagRecord.localModifiedAt = record.modificationDate
                tagRecord.isDeleted = false
                try tagRecord.save(db)
            }

        case "KTIdentity":
            // Identity 包含设备相关的 security-scoped bookmark，不跨设备同步
            break

        case "KTSnippet":
            let snippet = converter.toSnippet(from: record)
            try database.write { db in
                var snippetRecord = SnippetRecord(from: snippet)
                snippetRecord.ckRecordSystemFields = systemFieldsData
                snippetRecord.syncStatus = "synced"
                snippetRecord.localModifiedAt = record.modificationDate
                snippetRecord.isDeleted = false
                try snippetRecord.save(db)
            }

        default:
            break
        }
    }

    /// 将一条远端删除操作应用到本地数据库。
    ///
    /// 由于 recordID 不携带 recordType 信息，需要在所有同步表中尝试删除。
    /// 同一个 UUID 只会存在于一张表中，所以实际只会删除一条记录。
    ///
    /// - Parameter recordID: 被删除的 CKRecord 的 ID
    /// - Throws: 数据库写入错误
    private func applyRemoteDelete(_ recordID: CKRecord.ID) throws {
        let id = recordID.recordName

        // 在所有同步表中尝试删除（只有一张表会命中）
        // Identity 不参与同步，不在此处理
        try database.write { db in
            _ = try HostRecord.filter(Column("id") == id).deleteAll(db)
            _ = try HostGroupRecord.filter(Column("id") == id).deleteAll(db)
            _ = try HostTagRecord.filter(Column("id") == id).deleteAll(db)
            _ = try SnippetRecord.filter(Column("id") == id).deleteAll(db)
        }
    }

    // MARK: - 私有方法：构建 CKRecord

    /// 从本地数据库读取记录并构建对应的 CKRecord。
    ///
    /// 如果本地记录已有 ckRecordSystemFields（之前同步过），会从中恢复 CKRecord
    /// 以保留服务端的 change tag，避免推送时产生不必要的冲突。
    ///
    /// - Parameters:
    ///   - recordType: CloudKit 记录类型（如 "KTHost"、"KTHostGroup" 等）
    ///   - recordId: 记录的 UUID 字符串
    /// - Returns: 构建好的 CKRecord，如果记录不存在或 ID 格式无效则返回 nil
    /// - Throws: 数据库读取错误
    private func buildCKRecord(recordType: String, recordId: String) throws -> CKRecord? {
        // 验证 recordId 是合法的 UUID 格式
        guard UUID(uuidString: recordId) != nil else { return nil }

        switch recordType {
        case "KTHost":
            return try database.read { db in
                guard let record = try HostRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toHost(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTHostGroup":
            return try database.read { db in
                guard let record = try HostGroupRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toGroup(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTHostTag":
            return try database.read { db in
                guard let record = try HostTagRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toTag(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTIdentity":
            // Identity 是设备相关的，不参与同步
            return nil

        case "KTSnippet":
            return try database.read { db in
                guard let record = try SnippetRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toSnippet(), existingSystemFields: record.ckRecordSystemFields)
            }

        default:
            return nil
        }
    }

    // MARK: - 私有方法：带冲突解决的推送重试

    /// 推送记录到 CloudKit，自动处理冲突和批量限制。
    ///
    /// 错误处理策略：
    /// - **serverRecordChanged（冲突）**：使用 ConflictResolver 解决冲突后重试，最多 3 次
    /// - **limitExceeded（批量超限）**：将记录列表一分为二，分别递归推送
    /// - **changeTokenExpired（Token 过期）**：清除本地 Token，抛出异常触发全量同步
    /// - 其他错误：直接抛出
    ///
    /// - Parameters:
    ///   - records: 待推送的 CKRecord 数组
    ///   - retryCount: 当前重试次数（用于冲突解决的递归重试计数）
    /// - Returns: 成功保存的 CKRecord 数组（包含服务端返回的最新 change tag）
    /// - Throws: 超过重试次数或不可恢复的 CloudKit 错误
    private func pushWithRetry(records: [CKRecord], retryCount: Int = 0) async throws -> [CKRecord] {
        do {
            return try await cloudKit.saveRecords(records)
        } catch let error as CKError {
            switch error.code {
            case .serverRecordChanged:
                // 冲突：本地和服务端都修改了同一条记录
                // 最多重试 3 次，防止无限递归
                guard retryCount < 3 else { throw error }
                var resolvedRecords = records
                if let serverRecord = error.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord {
                    let clientRecord = error.userInfo[CKRecordChangedErrorClientRecordKey] as? CKRecord
                    let targetID = clientRecord?.recordID ?? serverRecord.recordID
                    if let index = resolvedRecords.firstIndex(where: { $0.recordID == targetID }) {
                        let local = resolvedRecords[index]
                        // 使用 last-writer-wins 策略解决冲突
                        let resolved = conflictResolver.resolve(local: local, server: serverRecord)
                        resolvedRecords[index] = resolved
                    }
                }
                // 使用解决后的记录重试推送
                return try await pushWithRetry(records: resolvedRecords, retryCount: retryCount + 1)

            case .limitExceeded:
                // 批量过大：CloudKit 限制单次操作的记录数量
                // 将记录列表一分为二，分别递归推送
                guard records.count > 1 else { throw error }
                let mid = records.count / 2
                let first = try await pushWithRetry(records: Array(records[..<mid]), retryCount: retryCount)
                let second = try await pushWithRetry(records: Array(records[mid...]), retryCount: retryCount)
                return first + second

            case .changeTokenExpired:
                // Change Token 过期：清除本地 Token，让调用方触发全量同步
                cloudKit.saveChangeToken(nil)
                throw error

            default:
                throw error
            }
        }
    }

    // MARK: - 私有方法：更新系统字段

    /// 将 CloudKit 返回的系统字段（change tag 等）保存到本地数据库。
    ///
    /// 推送成功后，CloudKit 会返回包含最新 change tag 的 CKRecord。
    /// 将其 systemFields 归档保存，下次推送同一条记录时可以恢复，
    /// 让 CloudKit 知道本地是基于哪个版本修改的，从而正确检测冲突。
    ///
    /// - Parameter record: CloudKit 推送成功后返回的 CKRecord
    /// - Throws: 数据库写入错误
    private func updateSystemFields(_ record: CKRecord) throws {
        let systemFieldsData = converter.archiveSystemFields(of: record)
        let id = record.recordID.recordName

        try database.write { db in
            // 根据 recordType 确定本地数据库表名
            let tableName: String
            switch record.recordType {
            case "KTHost": tableName = "host"
            case "KTHostGroup": tableName = "hostGroup"
            case "KTHostTag": tableName = "hostTag"
            case "KTIdentity": tableName = "identity"
            case "KTSnippet": tableName = "snippet"
            default: return
            }

            // 更新 systemFields 和 syncStatus
            try db.execute(
                sql: "UPDATE \(tableName) SET ckRecordSystemFields = ?, syncStatus = 'synced' WHERE id = ?",
                arguments: [systemFieldsData, id]
            )
        }
    }

    // MARK: - 私有方法：辅助工具

    /// 更新上次同步时间并持久化到 UserDefaults
    private func updateLastSyncDate() {
        lastSyncDate = Date()
        UserDefaults.standard.set(lastSyncDate, forKey: Constants.Auth.lastSyncDateKey)
    }

    /// 重新计算并更新待同步的变更数量
    private func updatePendingCount() {
        pendingChangeCount = (try? database.getUnsyncedChanges().count) ?? 0
    }

    /// 统一处理同步错误。
    ///
    /// 根据错误类型设置不同的状态：
    /// - 网络不可用/网络故障：保持 `.idle` 状态（会自动重试）
    /// - 其他错误：进入 `.error` 状态
    ///
    /// - Parameter error: 同步过程中捕获的错误
    private func handleSyncError(_ error: Error) {
        lastError = Self.friendlyErrorMessage(error)
        if let ckError = error as? CKError {
            switch ckError.code {
            case .networkUnavailable, .networkFailure:
                // 网络问题不算严重错误，保持 idle 等待网络恢复后自动重试
                status = .idle
            default:
                status = .error
            }
        } else {
            status = .error
        }
        print("[KeyTerm Sync] Error: \(error)")
    }

    /// 将 CloudKit 错误转换为用户友好的本地化提示信息。
    ///
    /// - Parameter error: 原始错误
    /// - Returns: 用户可读的中文/本地化错误描述
    private static func friendlyErrorMessage(_ error: Error) -> String {
        guard let ckError = error as? CKError else {
            return error.localizedDescription
        }
        switch ckError.code {
        case .networkUnavailable, .networkFailure:
            return String(localized: "Network unavailable, will retry automatically")
        case .serverRejectedRequest:
            return String(localized: "iCloud container not ready. Please verify iCloud (CloudKit) is configured in Xcode Signing & Capabilities.")
        case .notAuthenticated:
            return String(localized: "Please sign in to iCloud in System Settings")
        case .quotaExceeded:
            return String(localized: "iCloud storage is full")
        case .changeTokenExpired:
            return String(localized: "Sync token expired, re-syncing…")
        default:
            return ckError.localizedDescription
        }
    }
}
