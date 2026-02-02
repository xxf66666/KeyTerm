//
//  SnippetRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// ============================================================================
// 命令片段数据仓库 (SnippetRepository)
// 提供 Snippet 模型的 CRUD 操作、文件夹/标签查询、搜索和使用记录更新。
// 内部使用 SnippetRecord 进行 GRDB ORM 映射。
//
// 记录转换：Snippet（领域模型）⇄ SnippetRecord（数据库记录）
// - UUID ↔ String
// - [String] ↔ JSON String（tags 数组序列化为 JSON 字符串）
//
// 同步支持：与 HostRepository 相同的软删除和同步日志策略。
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// Snippet 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `Snippet` 领域模型与 SQLite 数据库之间的转换。
///
/// - Note: 仅供 `SnippetRepository` 内部使用。
struct SnippetRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "snippet"

    /// 片段 ID（UUID 字符串）
    var id: String
    /// 片段标题
    var title: String
    /// 命令内容
    var body: String
    /// 标签数组的 JSON 编码字符串
    var tags: String  // JSON encoded array
    /// 文件夹名称
    var folder: String?
    /// 排序序号
    var order: Int
    /// 创建时间
    var createdAt: Date
    /// 更新时间
    var updatedAt: Date
    /// 最后使用时间
    var lastUsedAt: Date?

    // MARK: 同步元数据
    /// CloudKit 系统字段序列化数据
    var ckRecordSystemFields: Data?
    /// 同步状态
    var syncStatus: String?
    /// 本地修改时间戳
    var localModifiedAt: Date?
    /// 软删除标记
    var isDeleted: Bool?

    /// 从 Snippet 领域模型构造数据库记录
    ///
    /// tags 数组通过 JSONEncoder 序列化为 JSON 字符串存储。
    ///
    /// - Parameter snippet: 源领域模型
    init(from snippet: Snippet) {
        self.id = snippet.id.uuidString
        self.title = snippet.title
        self.body = snippet.body
        // 将标签数组序列化为 JSON 字符串，失败时使用空数组
        self.tags = (try? JSONEncoder().encode(snippet.tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        self.folder = snippet.folder
        self.order = snippet.order
        self.createdAt = snippet.createdAt
        self.updatedAt = snippet.updatedAt
        self.lastUsedAt = snippet.lastUsedAt
    }

    /// 将数据库记录转换为 Snippet 领域模型
    ///
    /// 通过 JSONDecoder 反序列化 tags JSON 字符串为数组。
    ///
    /// - Returns: Snippet 实例
    func toSnippet() -> Snippet {
        // 反序列化 JSON 标签数组
        let tagsArray: [String] = {
            guard let data = tags.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return decoded
        }()

        return Snippet(
            id: UUID(uuidString: id) ?? UUID(),
            title: title,
            body: body,
            tags: tagsArray,
            folder: folder,
            order: order,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastUsedAt: lastUsedAt
        )
    }
}

// MARK: - 数据仓库

/// 命令片段数据仓库
///
/// 提供 `Snippet` 模型的完整数据访问层，支持文件夹分类、关键词搜索、
/// 最近使用排序和使用记录更新等功能。
///
/// - SeeAlso: `Snippet`、`SnippetRecord`、`AppDatabase`
final class SnippetRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = SnippetRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化片段仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有片段（排除软删除的记录）
    ///
    /// 排序规则：先按 order 升序，再按标题本地化排序。
    ///
    /// - Returns: 排序后的片段数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [Snippet] {
        try database.read { db in
            try SnippetRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// 根据 ID 获取单个片段
    ///
    /// - Parameter id: 片段 UUID
    /// - Returns: 匹配的片段，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> Snippet? {
        try database.read { db in
            try SnippetRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toSnippet()
        }
    }

    /// 保存片段（插入或更新）
    ///
    /// 流程：更新时间戳 → 判断新增/更新 → 设置同步元数据 → 持久化 → 记录同步日志
    ///
    /// - Parameter snippet: 要保存的片段
    /// - Throws: 数据库写入错误
    func save(_ snippet: Snippet) throws {
        var updatedSnippet = snippet
        updatedSnippet.updatedAt = Date()

        let isNew = try database.read { db in
            try SnippetRecord.filter(Column("id") == snippet.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = SnippetRecord(from: updatedSnippet)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        // 记录同步变更日志
        database.logSyncChange(
            recordType: "KTSnippet",
            recordId: snippet.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// 删除片段
    ///
    /// 已登录时软删除，未登录时物理删除。
    ///
    /// - Parameter snippet: 要删除的片段
    /// - Throws: 数据库写入错误
    func delete(_ snippet: Snippet) throws {
        if AuthState.shared.isLoggedIn {
            // 软删除
            try database.write { db in
                try db.execute(
                    sql: "UPDATE snippet SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), snippet.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTSnippet", recordId: snippet.id.uuidString, changeType: "delete")
        } else {
            // 物理删除
            try database.write { db in
                _ = try SnippetRecord
                    .filter(Column("id") == snippet.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// 根据 ID 删除片段
    ///
    /// - Parameter id: 片段 UUID
    /// - Throws: 数据库写入错误
    func delete(id: UUID) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE snippet SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTSnippet", recordId: id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try SnippetRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    // MARK: - 查询操作

    /// 获取指定文件夹中的片段
    ///
    /// - Parameter folder: 文件夹名称，nil 表示获取根目录（无文件夹）的片段
    /// - Returns: 片段数组，按 order 和标题排序
    /// - Throws: 数据库读取错误
    func getByFolder(_ folder: String?) throws -> [Snippet] {
        try database.read { db in
            let query: QueryInterfaceRequest<SnippetRecord>
            if let folder = folder {
                // 查询指定文件夹的片段
                query = SnippetRecord.filter(Column("folder") == folder)
            } else {
                // 查询无文件夹（根目录）的片段
                query = SnippetRecord.filter(Column("folder") == nil)
            }
            return try query
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// 获取所有唯一的文件夹名称
    ///
    /// 使用 SQL DISTINCT 查询，排除 NULL 值。
    ///
    /// - Returns: 文件夹名称数组，按字母排序
    /// - Throws: 数据库读取错误
    func getAllFolders() throws -> [String] {
        try database.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT DISTINCT folder FROM snippet WHERE folder IS NOT NULL ORDER BY folder"
            )
        }
    }

    /// 获取最近使用的片段
    ///
    /// 按最后使用时间降序排列，只返回有使用记录的片段。
    ///
    /// - Parameter limit: 返回数量上限，默认 10
    /// - Returns: 最近使用的片段数组
    /// - Throws: 数据库读取错误
    func getRecent(limit: Int = 10) throws -> [Snippet] {
        try database.read { db in
            try SnippetRecord
                .filter(Column("lastUsedAt") != nil)
                .order(Column("lastUsedAt").desc)
                .limit(limit)
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// 按关键词搜索片段
    ///
    /// 在标题、内容、标签和文件夹字段中进行模糊匹配。
    /// 使用 SQL LIKE 操作符，模式为 `%keyword%`。
    ///
    /// - Parameter keyword: 搜索关键词
    /// - Returns: 匹配的片段数组
    /// - Throws: 数据库读取错误
    func search(keyword: String) throws -> [Snippet] {
        let pattern = "%\(keyword)%"
        return try database.read { db in
            try SnippetRecord
                .filter(
                    Column("title").like(pattern) ||
                    Column("body").like(pattern) ||
                    Column("tags").like(pattern) ||
                    Column("folder").like(pattern)
                )
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// 更新片段的最后使用时间
    ///
    /// 在用户通过 Command Palette 插入片段时调用。
    ///
    /// - Parameter snippet: 被使用的片段
    /// - Throws: 数据库写入错误
    func updateLastUsed(_ snippet: Snippet) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE snippet SET lastUsedAt = ?, updatedAt = ? WHERE id = ?",
                arguments: [Date(), Date(), snippet.id.uuidString]
            )
        }
    }

    /// 获取指定文件夹中下一个可用的排序序号
    ///
    /// 返回该文件夹内当前最大 order 值加 1。
    ///
    /// - Parameter folder: 文件夹名称，nil 表示根目录
    /// - Returns: 下一个排序序号
    /// - Throws: 数据库读取错误
    func getNextOrder(folder: String?) throws -> Int {
        try database.read { db in
            let query: String
            let arguments: StatementArguments

            if let folder = folder {
                query = "SELECT COALESCE(MAX(\"order\"), -1) + 1 FROM snippet WHERE folder = ?"
                arguments = [folder]
            } else {
                query = "SELECT COALESCE(MAX(\"order\"), -1) + 1 FROM snippet WHERE folder IS NULL"
                arguments = []
            }

            return try Int.fetchOne(db, sql: query, arguments: arguments) ?? 0
        }
    }

    /// 获取片段总数
    ///
    /// - Returns: 数据库中的片段记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try SnippetRecord.fetchCount(db)
        }
    }
}
