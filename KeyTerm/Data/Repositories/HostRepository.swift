//
//  HostRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 主机数据仓库 (HostRepository)
// 提供 Host 模型的完整 CRUD 操作和常用查询方法。
// 内部使用 HostRecord 作为 GRDB 数据库记录层，实现领域模型与数据库的解耦。
//
// 记录转换：Host（领域模型）⇄ HostRecord（数据库记录）
// - UUID ↔ String（数据库中 UUID 以文本形式存储）
// - [String] ↔ JSON String（tags 数组序列化为 JSON 字符串）
// - ConnectionStatus ↔ String（枚举使用 rawValue 存储）
//
// 同步支持：
// - 写入操作会设置 syncStatus = "pending" 和 localModifiedAt
// - 通过 logSyncChange() 记录变更日志，供 CloudKit 同步引擎消费
// - 登录状态下删除采用软删除（isDeleted = 1），未登录时物理删除
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// Host 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `Host` 领域模型与 SQLite 数据库之间的转换。
/// 所有字段使用数据库原生类型（String、Int、Date 等），UUID 以文本形式存储。
///
/// - Note: 仅供 `HostRepository` 内部使用，外部代码应直接使用 `Host` 模型。
struct HostRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "host"

    /// 主机 ID（UUID 字符串）
    var id: String
    /// 主机别名
    var alias: String
    /// 主机地址
    var hostname: String
    /// SSH 用户名
    var user: String?
    /// SSH 端口
    var port: Int
    /// 分组 ID（UUID 字符串）
    var groupId: String?
    /// 标签数组的 JSON 编码字符串（如 '["Production","Testing"]'）
    var tags: String  // JSON encoded array
    /// 用户备注
    var notes: String?
    /// 是否收藏
    var isFavorite: Bool
    /// ProxyJump 跳板机配置
    var proxyJump: String?
    /// 身份认证 ID（UUID 字符串）
    var identityId: String?
    /// 额外 SSH 选项
    var extraOptions: String?
    /// 自定义图标名称
    var iconName: String?
    /// 创建时间
    var createdAt: Date
    /// 更新时间
    var updatedAt: Date
    /// 最后连接时间
    var lastConnectedAt: Date?
    /// 最后连接状态（success/failed）
    var lastStatus: String?

    // MARK: 同步元数据
    /// CloudKit 系统字段序列化数据
    var ckRecordSystemFields: Data?
    /// 同步状态（pending/synced/conflict）
    var syncStatus: String?
    /// 本地修改时间戳
    var localModifiedAt: Date?
    /// 软删除标记
    var isDeleted: Bool?

    /// 从 Host 领域模型构造数据库记录
    ///
    /// 转换规则：
    /// - UUID → String（使用 uuidString）
    /// - [String] → JSON String（使用 JSONEncoder 序列化）
    /// - ConnectionStatus → String（使用 rawValue）
    ///
    /// - Parameter host: 源领域模型
    init(from host: Host) {
        self.id = host.id.uuidString
        self.alias = host.alias
        self.hostname = host.hostname
        self.user = host.user
        self.port = host.port
        self.groupId = host.groupId?.uuidString
        // 将标签数组序列化为 JSON 字符串，失败时使用空数组
        self.tags = (try? JSONEncoder().encode(host.tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        self.notes = host.notes
        self.isFavorite = host.isFavorite
        self.proxyJump = host.proxyJump
        self.identityId = host.identityId?.uuidString
        self.extraOptions = host.extraOptions
        self.iconName = host.iconName
        self.createdAt = host.createdAt
        self.updatedAt = host.updatedAt
        self.lastConnectedAt = host.lastConnectedAt
        self.lastStatus = host.lastStatus?.rawValue
    }

    /// 将数据库记录转换为 Host 领域模型
    ///
    /// 转换规则：
    /// - String → UUID（解析失败时生成新 UUID）
    /// - JSON String → [String]（解析失败时返回空数组）
    /// - String → ConnectionStatus（解析失败时返回 nil）
    ///
    /// - Returns: Host 领域模型实例
    func toHost() -> Host {
        // 反序列化 JSON 标签数组
        let tagsArray: [String] = {
            guard let data = tags.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return decoded
        }()

        return Host(
            id: UUID(uuidString: id) ?? UUID(),
            alias: alias,
            hostname: hostname,
            user: user,
            port: port,
            groupId: groupId.flatMap { UUID(uuidString: $0) },
            tags: tagsArray,
            notes: notes,
            isFavorite: isFavorite,
            proxyJump: proxyJump,
            identityId: identityId.flatMap { UUID(uuidString: $0) },
            extraOptions: extraOptions,
            iconName: iconName,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastConnectedAt: lastConnectedAt,
            lastStatus: lastStatus.flatMap { Host.ConnectionStatus(rawValue: $0) }
        )
    }
}

// MARK: - 数据仓库

/// 主机数据仓库
///
/// 提供 `Host` 模型的完整数据访问层，包括 CRUD 操作、多种查询方式、
/// 收藏切换和连接状态更新等功能。所有操作通过 `AppDatabase` 执行。
///
/// - Note: 该类为 `Sendable`，线程安全。写入操作自动记录同步日志。
/// - SeeAlso: `Host`、`HostRecord`、`AppDatabase`
final class HostRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = HostRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化主机仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有主机（排除软删除的记录）
    ///
    /// 使用 GRDB 查询 DSL：
    /// - `filter`: 排除 isDeleted == true 的记录
    /// - `order`: 按别名进行本地化大小写不敏感排序
    ///
    /// - Returns: 按别名排序的主机数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 根据 ID 获取单个主机
    ///
    /// - Parameter id: 主机 UUID
    /// - Returns: 匹配的主机，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> Host? {
        try database.read { db in
            try HostRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toHost()
        }
    }

    /// 保存主机（插入或更新）
    ///
    /// 流程：
    /// 1. 更新 updatedAt 时间戳
    /// 2. 检查记录是否已存在（判断新增/更新）
    /// 3. 设置同步元数据（localModifiedAt、syncStatus）
    /// 4. 使用 GRDB 的 save() 自动选择 INSERT 或 UPDATE
    /// 5. 记录同步变更日志
    ///
    /// - Parameter host: 要保存的主机模型
    /// - Throws: 数据库写入错误
    func save(_ host: Host) throws {
        var updatedHost = host
        updatedHost.updatedAt = Date()

        // 判断是新增还是更新
        let isNew = try database.read { db in
            try HostRecord.filter(Column("id") == host.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = HostRecord(from: updatedHost)
            record.localModifiedAt = Date()     // 记录本地修改时间
            record.syncStatus = "pending"        // 标记为待同步
            try record.save(db)                  // GRDB 自动选择 INSERT/UPDATE
        }

        // 记录同步变更日志（仅登录状态下生效）
        database.logSyncChange(
            recordType: "KTHost",
            recordId: host.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// 删除主机
    ///
    /// 删除策略根据登录状态不同：
    /// - 已登录：软删除（设置 isDeleted = 1），保留记录供 CloudKit 同步
    /// - 未登录：物理删除，直接从数据库移除记录
    ///
    /// - Parameter host: 要删除的主机
    /// - Throws: 数据库写入错误
    func delete(_ host: Host) throws {
        if AuthState.shared.isLoggedIn {
            // 软删除：标记为已删除，等待同步后清理
            try database.write { db in
                try db.execute(
                    sql: "UPDATE host SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), host.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHost", recordId: host.id.uuidString, changeType: "delete")
        } else {
            // 物理删除：直接移除记录
            try database.write { db in
                _ = try HostRecord
                    .filter(Column("id") == host.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// 根据 ID 删除主机
    ///
    /// - Parameter id: 要删除的主机 UUID
    /// - Throws: 数据库写入错误
    func delete(id: UUID) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE host SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHost", recordId: id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    // MARK: - 查询操作

    /// 获取所有收藏的主机
    ///
    /// - Returns: 收藏主机数组，按别名排序
    /// - Throws: 数据库读取错误
    func getFavorites() throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("isFavorite") == true)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 获取最近连接的主机
    ///
    /// 按最后连接时间降序排列，只返回有连接记录的主机。
    ///
    /// - Parameter limit: 返回数量上限，默认 10
    /// - Returns: 最近连接的主机数组
    /// - Throws: 数据库读取错误
    func getRecent(limit: Int = 10) throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("lastConnectedAt") != nil)
                .order(Column("lastConnectedAt").desc)
                .limit(limit)
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 获取指定分组下的所有主机
    ///
    /// - Parameter groupId: 分组 UUID
    /// - Returns: 该分组下的主机数组，按别名排序
    /// - Throws: 数据库读取错误
    func getByGroup(groupId: UUID) throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("groupId") == groupId.uuidString)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 按关键词搜索主机
    ///
    /// 在别名、主机地址、用户名、备注和标签字段中进行模糊匹配。
    /// 使用 SQL LIKE 操作符，模式为 `%keyword%`。
    ///
    /// - Parameter keyword: 搜索关键词
    /// - Returns: 匹配的主机数组，按别名排序
    /// - Throws: 数据库读取错误
    func search(keyword: String) throws -> [Host] {
        let pattern = "%\(keyword)%"
        return try database.read { db in
            try HostRecord
                .filter(
                    Column("alias").like(pattern) ||
                    Column("hostname").like(pattern) ||
                    Column("user").like(pattern) ||
                    Column("notes").like(pattern) ||
                    Column("tags").like(pattern)
                )
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 更新主机的最后连接时间和状态
    ///
    /// 在 SSH 连接成功或失败后调用，使用原始 SQL 更新以提高效率。
    ///
    /// - Parameter host: 目标主机
    /// - Parameter status: 连接状态（success/failed）
    /// - Throws: 数据库写入错误
    func updateLastConnected(_ host: Host, status: Host.ConnectionStatus) throws {
        try database.write { db in
            try db.execute(
                sql: """
                    UPDATE host
                    SET lastConnectedAt = ?, lastStatus = ?, updatedAt = ?
                    WHERE id = ?
                    """,
                arguments: [Date(), status.rawValue, Date(), host.id.uuidString]
            )
        }
    }

    /// 切换主机的收藏状态
    ///
    /// 使用 SQL NOT 操作符原地翻转 isFavorite 值。
    ///
    /// - Parameter host: 目标主机
    /// - Throws: 数据库写入错误
    func toggleFavorite(_ host: Host) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE host SET isFavorite = NOT isFavorite, updatedAt = ? WHERE id = ?",
                arguments: [Date(), host.id.uuidString]
            )
        }
    }

    /// 获取使用指定身份认证的所有主机
    ///
    /// 用于检查某个 Identity 是否仍被引用（删除前校验）。
    ///
    /// - Parameter identityId: 身份认证 UUID
    /// - Returns: 引用该身份的主机数组
    /// - Throws: 数据库读取错误
    func getByIdentity(identityId: UUID) throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("identityId") == identityId.uuidString)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// 获取主机总数
    ///
    /// - Returns: 数据库中的主机记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try HostRecord.fetchCount(db)
        }
    }
}
