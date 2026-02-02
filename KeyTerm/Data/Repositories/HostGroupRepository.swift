//
//  HostGroupRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// 主机分组数据仓库 (HostGroupRepository)
// 提供 HostGroup 模型的 CRUD 操作和排序管理。
// 内部使用 HostGroupRecord 进行 GRDB ORM 映射。
//
// 记录转换：HostGroup（领域模型）⇄ HostGroupRecord（数据库记录）
// - UUID ↔ String
//
// 同步支持：与 HostRepository 相同的软删除和同步日志策略。
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// HostGroup 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `HostGroup` 领域模型与 SQLite 数据库之间的转换。
///
/// - Note: 仅供 `HostGroupRepository` 内部使用。
struct HostGroupRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "hostGroup"

    /// 分组 ID（UUID 字符串）
    var id: String
    /// 分组名称
    var name: String
    /// SF Symbols 图标名称
    var icon: String?
    /// 排序序号
    var order: Int
    /// 创建时间
    var createdAt: Date

    // MARK: 同步元数据
    /// CloudKit 系统字段序列化数据
    var ckRecordSystemFields: Data?
    /// 同步状态
    var syncStatus: String?
    /// 本地修改时间戳
    var localModifiedAt: Date?
    /// 软删除标记
    var isDeleted: Bool?

    /// 从 HostGroup 领域模型构造数据库记录
    ///
    /// - Parameter group: 源领域模型
    init(from group: HostGroup) {
        self.id = group.id.uuidString
        self.name = group.name
        self.icon = group.icon
        self.order = group.order
        self.createdAt = group.createdAt
    }

    /// 将数据库记录转换为 HostGroup 领域模型
    ///
    /// - Returns: HostGroup 实例
    func toGroup() -> HostGroup {
        HostGroup(
            id: UUID(uuidString: id) ?? UUID(),
            name: name,
            icon: icon,
            order: order,
            createdAt: createdAt
        )
    }
}

// MARK: - 数据仓库

/// 主机分组数据仓库
///
/// 提供 `HostGroup` 模型的完整数据访问层。支持软删除和 iCloud 同步日志。
///
/// - SeeAlso: `HostGroup`、`HostGroupRecord`、`AppDatabase`
final class HostGroupRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = HostGroupRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化分组仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有分组（排除软删除的记录）
    ///
    /// 排序规则：先按 order 升序，再按名称本地化排序。
    ///
    /// - Returns: 排序后的分组数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [HostGroup] {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order").asc, Column("name").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toGroup() }
        }
    }

    /// 根据 ID 获取单个分组
    ///
    /// - Parameter id: 分组 UUID
    /// - Returns: 匹配的分组，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> HostGroup? {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toGroup()
        }
    }

    /// 保存分组（插入或更新）
    ///
    /// 流程：判断新增/更新 → 设置同步元数据 → 持久化 → 记录同步日志
    ///
    /// - Parameter group: 要保存的分组
    /// - Throws: 数据库写入错误
    func save(_ group: HostGroup) throws {
        let isNew = try database.read { db in
            try HostGroupRecord.filter(Column("id") == group.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = HostGroupRecord(from: group)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        // 记录同步变更日志
        database.logSyncChange(
            recordType: "KTHostGroup",
            recordId: group.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// 删除分组
    ///
    /// 已登录时软删除，未登录时物理删除。
    ///
    /// - Parameter group: 要删除的分组
    /// - Throws: 数据库写入错误
    func delete(_ group: HostGroup) throws {
        try clearGroupReferences(groupId: group.id)
        if AuthState.shared.isLoggedIn {
            // 软删除
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostGroup SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), group.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostGroup", recordId: group.id.uuidString, changeType: "delete")
        } else {
            // 物理删除
            try database.write { db in
                _ = try HostGroupRecord
                    .filter(Column("id") == group.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// 根据 ID 删除分组
    ///
    /// - Parameter id: 分组 UUID
    /// - Throws: 数据库写入错误
    func delete(id: UUID) throws {
        if let group = try get(id: id) {
            try delete(group)
            return
        }
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostGroup SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostGroup", recordId: id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostGroupRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    // MARK: - 关联清理

    private func clearGroupReferences(groupId: UUID) throws {
        let hosts = try HostRepository.shared.getByGroup(groupId: groupId)
        for var host in hosts {
            host.groupId = nil
            try HostRepository.shared.save(host)
        }
    }

    /// 获取分组总数（排除软删除）
    ///
    /// - Returns: 有效分组数量
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .fetchCount(db)
        }
    }

    /// 获取下一个可用的排序序号
    ///
    /// 返回当前最大 order 值加 1，用于新建分组时自动分配排序位置。
    ///
    /// - Returns: 下一个排序序号
    /// - Throws: 数据库读取错误
    func nextOrder() throws -> Int {
        try database.read { db in
            let maxOrder = try Int.fetchOne(db, sql: "SELECT MAX(\"order\") FROM hostGroup") ?? -1
            return maxOrder + 1
        }
    }
}
