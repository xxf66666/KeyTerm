//
//  HostTagRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// ============================================================================
// 主机标签数据仓库 (HostTagRepository)
// 提供 HostTag 模型的 CRUD 操作、默认标签初始化和排序管理。
// 内部使用 HostTagRecord 进行 GRDB ORM 映射。
//
// 记录转换：HostTag（领域模型）⇄ HostTagRecord（数据库记录）
// - UUID ↔ String
//
// 特殊功能：
// - initializeDefaultsIfNeeded(): 首次运行时自动插入默认标签
// - get(name:): 按名称精确查找（利用数据库唯一约束）
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// HostTag 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `HostTag` 领域模型与 SQLite 数据库之间的转换。
///
/// - Note: 仅供 `HostTagRepository` 内部使用。
struct HostTagRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "hostTag"

    /// 标签 ID（UUID 字符串）
    var id: String
    /// 标签名称
    var name: String
    /// 十六进制颜色值
    var colorHex: String?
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

    /// 从 HostTag 领域模型构造数据库记录
    ///
    /// - Parameter tag: 源领域模型
    init(from tag: HostTag) {
        self.id = tag.id.uuidString
        self.name = tag.name
        self.colorHex = tag.colorHex
        self.order = tag.order
        self.createdAt = tag.createdAt
    }

    /// 将数据库记录转换为 HostTag 领域模型
    ///
    /// - Returns: HostTag 实例
    func toTag() -> HostTag {
        HostTag(
            id: UUID(uuidString: id) ?? UUID(),
            name: name,
            colorHex: colorHex,
            order: order,
            createdAt: createdAt
        )
    }
}

// MARK: - 数据仓库

/// 主机标签数据仓库
///
/// 提供 `HostTag` 模型的完整数据访问层，包括默认标签的初始化。
/// 支持按名称精确查找（数据库中 name 字段有唯一约束）。
///
/// - SeeAlso: `HostTag`、`HostTagRecord`、`AppDatabase`
final class HostTagRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = HostTagRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化标签仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有标签（排除软删除的记录）
    ///
    /// 排序规则：先按 order 升序，再按名称本地化排序。
    ///
    /// - Returns: 排序后的标签数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [HostTag] {
        try database.read { db in
            try HostTagRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order").asc, Column("name").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toTag() }
        }
    }

    /// 根据 ID 获取单个标签
    ///
    /// - Parameter id: 标签 UUID
    /// - Returns: 匹配的标签，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> HostTag? {
        try database.read { db in
            try HostTagRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toTag()
        }
    }

    /// 根据名称获取标签
    ///
    /// 利用数据库中 name 字段的唯一约束进行精确匹配。
    ///
    /// - Parameter name: 标签名称
    /// - Returns: 匹配的标签，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(name: String) throws -> HostTag? {
        try database.read { db in
            try HostTagRecord
                .filter(Column("name") == name)
                .fetchOne(db)?
                .toTag()
        }
    }

    /// 保存标签（插入或更新）
    ///
    /// 流程：判断新增/更新 → 设置同步元数据 → 持久化 → 记录同步日志
    ///
    /// - Parameter tag: 要保存的标签
    /// - Throws: 数据库写入错误
    func save(_ tag: HostTag) throws {
        let isNew = try database.read { db in
            try HostTagRecord.filter(Column("id") == tag.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = HostTagRecord(from: tag)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        // 记录同步变更日志
        database.logSyncChange(
            recordType: "KTHostTag",
            recordId: tag.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// 删除标签
    ///
    /// 已登录时软删除，未登录时物理删除。
    ///
    /// - Parameter tag: 要删除的标签
    /// - Throws: 数据库写入错误
    func delete(_ tag: HostTag) throws {
        try clearTagReferences(tagName: tag.name)
        if AuthState.shared.isLoggedIn {
            // 软删除
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostTag SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), tag.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostTag", recordId: tag.id.uuidString, changeType: "delete")
        } else {
            // 物理删除
            try database.write { db in
                _ = try HostTagRecord
                    .filter(Column("id") == tag.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// 根据 ID 删除标签
    ///
    /// - Parameter id: 标签 UUID
    /// - Throws: 数据库写入错误
    func delete(id: UUID) throws {
        if let tag = try get(id: id) {
            try delete(tag)
            return
        }

        if AuthState.shared.isLoggedIn {
            // 软删除
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostTag SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostTag", recordId: id.uuidString, changeType: "delete")
        } else {
            // 物理删除
            try database.write { db in
                _ = try HostTagRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// 获取标签总数
    ///
    /// - Returns: 数据库中的标签记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try HostTagRecord.fetchCount(db)
        }
    }

    /// 初始化默认标签（仅在数据库为空时执行）
    ///
    /// 检查标签表是否为空，如果是则插入 `HostTag.defaults` 中定义的
    /// 三个默认标签（Production / Development / Testing）。
    /// 在 `AppDatabase.init()` 中被调用。
    ///
    /// - Throws: 数据库读写错误
    func initializeDefaultsIfNeeded() throws {
        let count = try count()
        if count == 0 {
            for tag in HostTag.defaults {
                try save(tag)
            }
        }
    }

    /// 获取下一个可用的排序序号
    ///
    /// - Returns: 下一个排序序号
    /// - Throws: 数据库读取错误
    func nextOrder() throws -> Int {
        try database.read { db in
            let maxOrder = try Int.fetchOne(db, sql: "SELECT MAX(\"order\") FROM hostTag") ?? -1
            return maxOrder + 1
        }
    }

    // MARK: - 关联清理

    private func clearTagReferences(tagName: String) throws {
        let hosts = try HostRepository.shared.getAll()
        for var host in hosts where host.tags.contains(tagName) {
            host.tags.removeAll { $0 == tagName }
            try HostRepository.shared.save(host)
        }
    }
}
