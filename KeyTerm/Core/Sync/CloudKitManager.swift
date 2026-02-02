//
//  CloudKitManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// CloudKitManager — CloudKit 底层操作封装
//
// 职责：
//   1. 管理 CloudKit 私有数据库的自定义 Zone（创建/删除）
//   2. 管理 Zone 变更订阅（Subscription），用于接收远程推送通知
//   3. 封装 CKRecord 的增删查操作（save/delete/fetch）
//   4. 利用 CKFetchRecordZoneChangesOperation 实现基于 Change Token 的增量拉取
//   5. 持久化 CKServerChangeToken 到 UserDefaults
//
// 设计说明：
//   - 使用自定义 Zone（而非 default zone）以支持增量变更拉取和原子性操作
//   - 所有操作基于 privateCloudDatabase，数据对用户私有
//   - 标记 Sendable，可安全地从任何线程/Actor 调用
//
// 关联组件：
//   - SyncEngine：上层协调器，调用本类执行实际的 CloudKit 操作
//   - Constants.CloudKit：容器标识符、Zone 名称、Subscription ID 等常量
// ============================================================================

import CloudKit
import Foundation

/// CloudKit 底层操作封装，提供 Zone 管理、记录增删查、增量变更拉取等功能。
///
/// 所有操作均基于 `privateCloudDatabase`（iCloud 私有数据库），数据仅对当前用户可见。
/// 使用自定义 `CKRecordZone`（而非 default zone）以获得以下能力：
/// - 基于 `CKServerChangeToken` 的增量变更拉取
/// - 原子性批量保存（`isAtomic = true`）
///
/// - Note: 标记 `Sendable`，可从任意 Actor 或线程安全调用
final class CloudKitManager: Sendable {
    /// CloudKit 容器实例，使用 Constants 中配置的容器标识符
    let container: CKContainer
    /// 私有数据库引用，所有同步数据存储在此
    let privateDatabase: CKDatabase
    /// 自定义 Zone 的 ID，所有同步记录都在此 Zone 内
    let zoneID: CKRecordZone.ID

    /// 初始化 CloudKit 管理器。
    ///
    /// 使用 `Constants.CloudKit.containerIdentifier` 创建容器，
    /// 并配置私有数据库和自定义 Zone ID。
    init() {
        self.container = CKContainer(identifier: Constants.CloudKit.containerIdentifier)
        self.privateDatabase = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(
            zoneName: Constants.CloudKit.zoneName,
            ownerName: CKCurrentUserDefaultName
        )
    }

    // MARK: - Zone 管理

    /// 创建自定义 Zone（如果尚未存在）。
    ///
    /// CloudKit 会自动忽略已存在的 Zone，因此可以安全地重复调用。
    /// 自定义 Zone 是增量同步的前提条件——default zone 不支持
    /// `CKFetchRecordZoneChangesOperation`。
    ///
    /// - Throws: CloudKit 网络错误或账号未登录错误
    func createZoneIfNeeded() async throws {
        let zone = CKRecordZone(zoneID: zoneID)
        let _ = try await privateDatabase.modifyRecordZones(saving: [zone], deleting: [])
    }

    // MARK: - 订阅管理

    /// 创建 Zone 变更订阅（如果尚未存在）。
    ///
    /// 订阅（Subscription）用于在远端数据变更时向本设备发送静默推送通知。
    /// 收到通知后，应用会调用 `SyncEngine.handleRemoteNotification()` 触发增量拉取。
    ///
    /// 流程：
    /// 1. 先检查同名订阅是否已存在（通过 subscriptionID 查询）
    /// 2. 如果已存在则直接返回，避免重复创建
    /// 3. 如果不存在则创建 `CKRecordZoneSubscription`，配置静默通知
    ///
    /// - Note: `shouldSendContentAvailable = true` 表示发送静默通知（不弹窗），
    ///         应用在后台也能收到并处理
    /// - Throws: CloudKit 网络错误
    func createSubscriptionIfNeeded() async throws {
        let subscriptionID = Constants.CloudKit.subscriptionID

        // 检查订阅是否已存在
        do {
            let _ = try await privateDatabase.subscription(for: subscriptionID)
            return // 已存在，无需重复创建
        } catch {
            // 订阅不存在，继续创建
        }

        // 创建基于 Zone 的变更订阅
        let subscription = CKRecordZoneSubscription(
            zoneID: zoneID,
            subscriptionID: subscriptionID
        )
        // 配置静默推送通知（不显示 UI 提醒，仅唤醒应用处理数据）
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo

        let _ = try await privateDatabase.modifySubscriptions(saving: [subscription], deleting: [])
    }

    // MARK: - 记录操作

    /// 批量保存记录到 CloudKit。
    ///
    /// 使用 `CKModifyRecordsOperation` 执行批量保存：
    /// - `savePolicy = .changedKeys`：仅上传有变化的字段，减少网络流量
    /// - `isAtomic = true`：原子性操作，要么全部成功，要么全部失败
    ///
    /// - Parameter records: 要保存的 CKRecord 数组
    /// - Returns: 保存成功的 CKRecord 数组（包含服务端更新的 change tag 和系统字段）
    /// - Throws: CloudKit 网络错误或冲突错误（serverRecordChanged）
    func saveRecords(_ records: [CKRecord]) async throws -> [CKRecord] {
        guard !records.isEmpty else { return [] }

        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: nil)
        // 仅推送有变更的字段，减少带宽消耗
        operation.savePolicy = .changedKeys
        // 原子性：全部成功或全部失败
        operation.isAtomic = true

        return try await withCheckedThrowingContinuation { continuation in
            var saved: [CKRecord] = []
            var operationError: Error?

            // 每条记录保存结果的回调
            operation.perRecordSaveBlock = { _, result in
                switch result {
                case .success(let record):
                    saved.append(record)
                case .failure(let error):
                    operationError = error
                }
            }

            // 整个操作完成的回调
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    // 即使整体成功，也要检查是否有单条记录失败
                    if let error = operationError {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: saved)
                    }
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    /// 批量删除 CloudKit 记录。
    ///
    /// 使用 `CKModifyRecordsOperation` 执行批量删除：
    /// - `isAtomic = false`：非原子性，部分删除失败不影响其他记录
    ///
    /// - Parameter recordIDs: 要删除的 CKRecord.ID 数组
    /// - Throws: CloudKit 网络错误
    func deleteRecords(_ recordIDs: [CKRecord.ID]) async throws {
        guard !recordIDs.isEmpty else { return }

        let operation = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: recordIDs)
        // 非原子性：允许部分成功
        operation.isAtomic = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume()
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    /// 查询 Zone 内所有记录（基于 CKQuery 逐类型查询）。
    ///
    /// 遍历所有支持的 recordType，分别执行查询并汇总结果。
    /// 如果某个 recordType 在 CloudKit Schema 中不存在（首次使用），会跳过。
    ///
    /// - Returns: Zone 内所有记录的数组
    /// - Throws: CloudKit 网络错误
    func fetchAllRecords() async throws -> [CKRecord] {
        var allRecords: [CKRecord] = []
        // 所有支持同步的 recordType 列表
        let recordTypes = ["KTHost", "KTHostGroup", "KTHostTag", "KTIdentity", "KTSnippet"]

        for recordType in recordTypes {
            do {
                let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
                let records = try await fetchRecords(query: query)
                allRecords.append(contentsOf: records)
            } catch let error as CKError where error.code == .unknownItem {
                // Schema 中尚未创建该 recordType（首次使用时常见），跳过即可
                print("[KeyTerm CloudKit] Record type '\(recordType)' not found in schema, skipping")
                continue
            }
        }

        return allRecords
    }

    /// 使用 CKQuery 分页查询记录。
    ///
    /// 自动处理分页：通过 cursor 循环获取所有结果，
    /// 直到 cursor 为 nil（表示没有更多数据）。
    ///
    /// - Parameter query: CloudKit 查询对象
    /// - Returns: 查询到的所有 CKRecord
    /// - Throws: CloudKit 网络错误
    private func fetchRecords(query: CKQuery) async throws -> [CKRecord] {
        var allRecords: [CKRecord] = []
        var cursor: CKQueryOperation.Cursor?

        // 首次查询
        let (results, nextCursor) = try await privateDatabase.records(
            matching: query,
            inZoneWith: zoneID,
            resultsLimit: CKQueryOperation.maximumResults
        )

        for (_, result) in results {
            if case .success(let record) = result {
                allRecords.append(record)
            }
        }
        cursor = nextCursor

        // 分页循环：持续获取直到没有更多数据
        while let currentCursor = cursor {
            let (moreResults, moreCursor) = try await privateDatabase.records(
                continuingMatchFrom: currentCursor,
                resultsLimit: CKQueryOperation.maximumResults
            )
            for (_, result) in moreResults {
                if case .success(let record) = result {
                    allRecords.append(record)
                }
            }
            cursor = moreCursor
        }

        return allRecords
    }

    // MARK: - Zone 删除

    /// 删除自定义 Zone 及其中的所有记录。
    ///
    /// 删除 Zone 会级联删除该 Zone 内的所有 CKRecord。
    /// 通常用于"清除云端数据"操作。
    ///
    /// - Note: 删除后需要调用 `createZoneIfNeeded()` 重建 Zone 才能继续同步
    /// - Throws: CloudKit 网络错误
    func deleteZone() async throws {
        let _ = try await privateDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
    }

    // MARK: - 增量变更拉取

    /// 基于 Change Token 的增量变更拉取。
    ///
    /// 使用 `CKFetchRecordZoneChangesOperation` 获取自上次同步以来的所有变更：
    /// - token 为 nil 时：返回 Zone 内所有记录（等效于全量拉取）
    /// - token 有值时：仅返回 token 之后发生的变更和删除
    ///
    /// 返回三元组：
    /// - `changed`：新增或修改的 CKRecord 数组
    /// - `deleted`：被删除的记录 ID 和类型
    /// - `newToken`：新的 Change Token，调用方应保存以备下次使用
    ///
    /// - Parameter token: 上次同步时保存的 Change Token，首次传 nil
    /// - Returns: (变更记录, 删除记录, 新Token) 三元组
    /// - Throws: CloudKit 网络错误、Token 过期错误等
    func fetchChanges(since token: CKServerChangeToken?) async throws -> (
        changed: [CKRecord],
        deleted: [(CKRecord.ID, CKRecord.RecordType)],
        newToken: CKServerChangeToken?
    ) {
        try await withCheckedThrowingContinuation { continuation in
            var changedRecords: [CKRecord] = []
            var deletedRecordIDs: [(CKRecord.ID, CKRecord.RecordType)] = []
            var newToken: CKServerChangeToken?

            // 配置起始 Token（nil 表示从头开始）
            let config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
            config.previousServerChangeToken = token

            let operation = CKFetchRecordZoneChangesOperation(
                recordZoneIDs: [zoneID],
                configurationsByRecordZoneID: [zoneID: config]
            )

            // 回调：每条变更的记录
            operation.recordWasChangedBlock = { _, result in
                if case .success(let record) = result {
                    changedRecords.append(record)
                }
            }

            // 回调：每条被删除的记录
            operation.recordWithIDWasDeletedBlock = { recordID, recordType in
                deletedRecordIDs.append((recordID, recordType))
            }

            // 回调：Zone 的中间 Token 更新（大批量数据时可能多次触发）
            operation.recordZoneChangeTokensUpdatedBlock = { _, serverToken, _ in
                newToken = serverToken
            }

            // 回调：单个 Zone 拉取完成，获取最终 Token
            operation.recordZoneFetchResultBlock = { _, result in
                switch result {
                case .success(let (serverChangeToken, _, _)):
                    newToken = serverChangeToken
                case .failure:
                    break
                }
            }

            // 回调：整个操作完成
            operation.fetchRecordZoneChangesResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: (changedRecords, deletedRecordIDs, newToken))
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    // MARK: - Change Token 持久化

    /// 将 CKServerChangeToken 保存到 UserDefaults。
    ///
    /// Change Token 是增量同步的关键——它标记了上次拉取的位置，
    /// 下次拉取时只获取 Token 之后的变更，大幅减少数据传输量。
    ///
    /// - Parameter token: 要保存的 Token，传 nil 表示清除（下次将全量拉取）
    func saveChangeToken(_ token: CKServerChangeToken?) {
        guard let token = token else {
            UserDefaults.standard.removeObject(forKey: Constants.Auth.serverChangeTokenKey)
            return
        }
        // 使用 NSKeyedArchiver 序列化 Token 为 Data
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: Constants.Auth.serverChangeTokenKey)
        }
    }

    /// 从 UserDefaults 加载之前保存的 CKServerChangeToken。
    ///
    /// - Returns: 上次保存的 Token，如果不存在则返回 nil（将触发全量拉取）
    func loadChangeToken() -> CKServerChangeToken? {
        guard let data = UserDefaults.standard.data(forKey: Constants.Auth.serverChangeTokenKey) else {
            return nil
        }
        // 使用 NSKeyedUnarchiver 反序列化
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }
}
