//
//  IdentityRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// ============================================================================
// 身份认证数据仓库 (IdentityRepository)
// 提供 Identity 模型的 CRUD 操作、路径解析、有效性验证和引用检查。
// 内部使用 IdentityRecord 进行 GRDB ORM 映射。
//
// 记录转换：Identity（领域模型）⇄ IdentityRecord（数据库记录）
// - UUID ↔ String
// - IdentityType ↔ String（使用 rawValue）
//
// 密钥文件管理：
// - 通过 BookmarkManager 解析 Security-Scoped Bookmark 到实际文件路径
// - validateKeyfile() 检查密钥文件是否仍然可访问（沙盒 Bookmark 可能失效）
// - findKeyfileIdentity(matchingPath:) 按路径反查身份（导入时去重）
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// Identity 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `Identity` 领域模型与 SQLite 数据库之间的转换。
///
/// - Note: 仅供 `IdentityRepository` 内部使用。
struct IdentityRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "identity"

    /// 身份 ID（UUID 字符串）
    var id: String
    /// 认证类型（agent/keyfile/password 的 rawValue）
    var type: String
    /// Security-Scoped Bookmark 数据
    var keyPathBookmark: Data?
    /// 密钥文件显示名称
    var keyDisplayName: String?
    /// Keychain 引用标识
    var keychainRef: String?
    /// 创建时间
    var createdAt: Date
    /// 更新时间
    var updatedAt: Date

    // MARK: 同步元数据
    /// CloudKit 系统字段序列化数据
    var ckRecordSystemFields: Data?
    /// 同步状态
    var syncStatus: String?
    /// 本地修改时间戳
    var localModifiedAt: Date?
    /// 软删除标记
    var isDeleted: Bool?

    /// 从 Identity 领域模型构造数据库记录
    ///
    /// - Parameter identity: 源领域模型
    init(from identity: Identity) {
        self.id = identity.id.uuidString
        self.type = identity.type.rawValue
        self.keyPathBookmark = identity.keyPathBookmark
        self.keyDisplayName = identity.keyDisplayName
        self.keychainRef = identity.keychainRef
        self.createdAt = identity.createdAt
        self.updatedAt = identity.updatedAt
    }

    /// 将数据库记录转换为 Identity 领域模型
    ///
    /// - Note: type 解析失败时默认为 .password
    /// - Returns: Identity 实例
    func toIdentity() -> Identity {
        Identity(
            id: UUID(uuidString: id) ?? UUID(),
            type: Identity.IdentityType(rawValue: type) ?? .password,
            keyPathBookmark: keyPathBookmark,
            keyDisplayName: keyDisplayName,
            keychainRef: keychainRef,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

// MARK: - 数据仓库

/// 身份认证数据仓库
///
/// 提供 `Identity` 模型的完整数据访问层，包括 CRUD 操作、
/// 密钥文件路径解析、有效性验证和主机引用检查。
///
/// - SeeAlso: `Identity`、`IdentityRecord`、`BookmarkManager`
final class IdentityRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = IdentityRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化身份仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有身份认证（排除软删除的记录）
    ///
    /// 按创建时间降序排列（最新创建的排在前面）。
    ///
    /// - Returns: 身份认证数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [Identity] {
        try database.read { db in
            let records = try IdentityRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("createdAt").desc)
                .fetchAll(db)
            return records.map { $0.toIdentity() }
        }
    }

    /// 根据 ID 获取单个身份认证
    ///
    /// - Parameter id: 身份 UUID
    /// - Returns: 匹配的身份认证，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> Identity? {
        try database.read { db in
            guard let record = try IdentityRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db) else {
                return nil
            }
            return record.toIdentity()
        }
    }

    /// 插入新的身份认证记录
    ///
    /// - Note: 此方法只执行 INSERT，若记录已存在会抛出错误。更新请使用 `update(_:)`。
    ///
    /// - Parameter identity: 要插入的身份认证
    /// - Throws: 数据库写入错误
    func save(_ identity: Identity) throws {
        var mutableIdentity = identity
        mutableIdentity.updatedAt = Date()

        try database.write { db in
            let record = IdentityRecord(from: mutableIdentity)
            try record.insert(db)
        }
    }

    /// 更新已有的身份认证记录
    ///
    /// - Note: 此方法只执行 UPDATE，若记录不存在会抛出错误。新增请使用 `save(_:)`。
    ///
    /// - Parameter identity: 要更新的身份认证
    /// - Throws: 数据库写入错误
    func update(_ identity: Identity) throws {
        var mutableIdentity = identity
        mutableIdentity.updatedAt = Date()

        try database.write { db in
            let record = IdentityRecord(from: mutableIdentity)
            try record.update(db)
        }
    }

    /// 删除身份认证
    ///
    /// - Parameter identity: 要删除的身份认证
    /// - Throws: 数据库写入错误
    func delete(_ identity: Identity) throws {
        if identity.type == .keyfile {
            PrivateKeyStore.shared.removeKeys(for: identity.id)
        }
        _ = try database.write { db in
            try IdentityRecord
                .filter(Column("id") == identity.id.uuidString)
                .deleteAll(db)
        }
    }

    /// 根据 ID 删除身份认证
    ///
    /// - Parameter id: 身份 UUID
    /// - Throws: 数据库写入错误
    func delete(id: UUID) throws {
        if let identity = try get(id: id) {
            try delete(identity)
            return
        }
        _ = try database.write { db in
            try IdentityRecord
                .filter(Column("id") == id.uuidString)
                .deleteAll(db)
        }
    }

    // MARK: - 查询操作

    /// 按认证类型获取身份列表
    ///
    /// - Parameter type: 认证类型（agent/keyfile/password）
    /// - Returns: 匹配类型的身份数组，按创建时间降序
    /// - Throws: 数据库读取错误
    func getByType(_ type: Identity.IdentityType) throws -> [Identity] {
        try database.read { db in
            let records = try IdentityRecord
                .filter(Column("type") == type.rawValue)
                .order(Column("createdAt").desc)
                .fetchAll(db)
            return records.map { $0.toIdentity() }
        }
    }

    /// 获取所有密钥文件类型的身份
    ///
    /// 便捷方法，等同于 `getByType(.keyfile)`。
    ///
    /// - Returns: 密钥文件身份数组
    /// - Throws: 数据库读取错误
    func getKeyfiles() throws -> [Identity] {
        try getByType(.keyfile)
    }

    /// 获取身份认证总数
    ///
    /// - Returns: 数据库中的身份记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try IdentityRecord.fetchCount(db)
        }
    }

    // MARK: - 路径解析

    /// 解析密钥文件身份的实际文件路径
    ///
    /// 通过 `BookmarkManager` 解析 Security-Scoped Bookmark 获取可访问的文件 URL。
    /// 仅对 keyfile 类型身份有效，其他类型返回 nil。
    ///
    /// - Parameter identity: 要解析的身份认证
    /// - Returns: 密钥文件的 URL，非 keyfile 类型或 Bookmark 无效时返回 nil
    /// - Throws: Bookmark 解析错误
    func resolvePath(for identity: Identity) throws -> URL? {
        // 仅 keyfile 类型支持路径解析
        guard identity.type == .keyfile else {
            return nil
        }

        guard let bookmark = identity.keyPathBookmark else {
            return nil
        }

        // 通过 BookmarkManager 解析 Security-Scoped Bookmark
        return try BookmarkManager.shared.resolveBookmark(bookmark)
    }

    /// 获取身份认证的人类可读路径描述
    ///
    /// 根据认证类型返回不同的描述：
    /// - keyfile: 密钥文件的实际路径（从 Bookmark 解析）或显示名称
    /// - agent: "SSH Agent"
    /// - password: "Password"
    ///
    /// - Parameter identity: 目标身份认证
    /// - Returns: 路径描述字符串
    func displayPath(for identity: Identity) -> String? {
        switch identity.type {
        case .keyfile:
            if let bookmark = identity.keyPathBookmark {
                // 从 Bookmark 中提取文件路径
                return BookmarkManager.shared.filePath(from: bookmark)
            }
            return identity.keyDisplayName

        case .agent:
            return "SSH Agent"

        case .password:
            return "Password"
        }
    }

    /// 验证密钥文件身份是否仍然可访问
    ///
    /// 检查 Security-Scoped Bookmark 是否仍然有效（文件未被移动/删除/权限撤销）。
    ///
    /// - Parameter identity: 要验证的身份认证
    /// - Returns: true 表示文件可访问，false 表示不可访问或非 keyfile 类型
    func validateKeyfile(for identity: Identity) -> Bool {
        guard identity.type == .keyfile,
              let bookmark = identity.keyPathBookmark else {
            return false
        }

        return BookmarkManager.shared.validateBookmark(bookmark)
    }

    /// 根据文件路径查找匹配的密钥文件身份
    ///
    /// 遍历所有 keyfile 类型身份，逐个解析 Bookmark 路径并比较。
    /// 用于 SSH Config 导入时检测重复。
    ///
    /// - Parameter path: 要匹配的文件路径
    /// - Returns: 匹配的身份，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func findKeyfileIdentity(matchingPath path: String) throws -> Identity? {
        let identities = try getKeyfiles()
        for identity in identities {
            guard let bookmark = identity.keyPathBookmark,
                  let identityPath = BookmarkManager.shared.filePath(from: bookmark) else {
                continue
            }
            if identityPath == path {
                return identity
            }
        }
        return nil
    }

    // MARK: - 批量操作

    /// 删除所有身份认证记录
    ///
    /// - Warning: 此操作不可逆，请谨慎使用。
    /// - Throws: 数据库写入错误
    func deleteAll() throws {
        _ = try database.write { db in
            try IdentityRecord.deleteAll(db)
        }
    }

    /// 查找被主机引用的身份 ID 列表
    ///
    /// 通过查询 host 表的 identityId 字段获取所有正在使用的身份 ID。
    /// 用于判断某个身份是否可以安全删除。
    ///
    /// - Returns: 被引用的身份 UUID 数组
    /// - Throws: 数据库读取错误
    func findReferencedIdentities() throws -> [UUID] {
        try database.read { db in
            // 使用 DISTINCT 去重，仅查询非空的 identityId
            let sql = """
                SELECT DISTINCT identityId
                FROM host
                WHERE identityId IS NOT NULL
                """

            let ids = try String.fetchAll(db, sql: sql)
            return ids.compactMap { UUID(uuidString: $0) }
        }
    }

    /// 检查身份是否被任何主机引用
    ///
    /// - Parameter identity: 要检查的身份认证
    /// - Returns: true 表示至少有一个主机引用了该身份
    /// - Throws: 数据库读取错误
    func isReferenced(_ identity: Identity) throws -> Bool {
        let referenced = try findReferencedIdentities()
        return referenced.contains(identity.id)
    }
}
