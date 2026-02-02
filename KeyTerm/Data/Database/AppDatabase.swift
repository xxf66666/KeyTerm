//
//  AppDatabase.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 应用数据库管理器 (AppDatabase)
// 基于 GRDB 框架封装的 SQLite 数据库管理单例。
// 负责数据库文件的创建与定位、Schema 迁移（v1~v8）、读写操作的统一入口，
// 以及 iCloud 同步变更日志的记录与查询。
//
// 架构说明：
// - 使用 GRDB 的 DatabaseQueue 串行访问模式，保证线程安全
// - 数据库文件位于 ~/Library/Application Support/KeyTerm/keyterm.sqlite
// - DEBUG 模式下 Schema 变更会自动清空数据库，加速开发迭代
// - 迁移版本从 v1 到 v8，每个版本对应一个功能里程碑
// ============================================================================

import Foundation
import GRDB

/// 应用数据库管理器
///
/// 使用 GRDB 框架管理 SQLite 数据库的单例类。提供统一的读写接口，
/// 管理所有数据库表的 Schema 迁移，并支持 iCloud 同步变更日志。
///
/// - Note: 该类为 `Sendable`，可安全跨线程使用。所有数据库操作通过
///   `read(_:)` 和 `write(_:)` 方法访问，内部由 `DatabaseQueue` 保证串行化。
/// - SeeAlso: `HostRepository`、`IdentityRepository` 等仓库类
final class AppDatabase: Sendable {
    /// 全局共享的数据库实例（单例）
    ///
    /// 首次访问时初始化数据库连接并执行所有迁移。
    /// 初始化失败将触发 `fatalError`，因为数据库是应用运行的基础依赖。
    static let shared: AppDatabase = {
        do {
            return try AppDatabase()
        } catch {
            fatalError("Failed to initialize database: \(error)")
        }
    }()

    /// GRDB 数据库队列，提供串行化的数据库访问
    private let dbQueue: DatabaseQueue

    /// 数据库文件的完整路径
    ///
    /// 位于 `~/Library/Application Support/KeyTerm/keyterm.sqlite`，
    /// 如果目录不存在会自动创建。
    private static var databasePath: String {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let appFolder = appSupport.appendingPathComponent("KeyTerm", isDirectory: true)

        // 确保应用目录存在
        try? FileManager.default.createDirectory(
            at: appFolder,
            withIntermediateDirectories: true
        )

        return appFolder.appendingPathComponent("keyterm.sqlite").path
    }

    /// 私有初始化方法
    ///
    /// 流程：
    /// 1. 打开/创建 SQLite 数据库文件
    /// 2. 执行所有未完成的 Schema 迁移
    /// 3. 初始化默认标签数据（首次运行时）
    ///
    /// - Throws: 数据库打开或迁移失败时抛出错误
    private init() throws {
        dbQueue = try DatabaseQueue(path: Self.databasePath)
        try migrator.migrate(dbQueue)

        // 首次运行时插入默认标签（Production / Development / Testing）
        try? HostTagRepository(database: self).initializeDefaultsIfNeeded()
    }

    // MARK: - 数据库迁移

    /// 数据库迁移管理器
    ///
    /// 包含从 v1 到 v8 的所有迁移版本。每个迁移使用唯一字符串标识，
    /// GRDB 会自动跟踪已执行的迁移，确保每个迁移只执行一次。
    ///
    /// - Note: DEBUG 模式下 `eraseDatabaseOnSchemaChange = true`，
    ///   当迁移定义发生变化时会自动清空数据库重建，加速开发迭代。
    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        #if DEBUG
        // DEBUG 模式：Schema 变更时自动清空数据库，免去手动删除的麻烦
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        // ----------------------------------------------------------------
        // v1: 基础表 —— 主机 (host) 和主机分组 (hostGroup)
        // 对应里程碑 M2，建立核心数据模型
        // ----------------------------------------------------------------
        migrator.registerMigration("v1") { db in
            // 创建主机表，存储所有 SSH 连接配置
            try db.create(table: "host") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("alias", .text).notNull()              // 主机别名
                t.column("hostname", .text).notNull()           // 主机地址
                t.column("user", .text)                         // SSH 用户名
                t.column("port", .integer).notNull().defaults(to: 22)  // SSH 端口
                t.column("groupId", .text)                      // 分组 ID（外键）
                t.column("tags", .text).notNull().defaults(to: "[]")   // 标签 JSON 数组
                t.column("notes", .text)                        // 用户备注
                t.column("isFavorite", .boolean).notNull().defaults(to: false) // 收藏标记
                t.column("proxyJump", .text)                    // ProxyJump 配置
                t.column("identityId", .text)                   // 身份认证 ID（外键）
                t.column("extraOptions", .text)                 // 额外 SSH 选项
                t.column("createdAt", .datetime).notNull()      // 创建时间
                t.column("updatedAt", .datetime).notNull()      // 更新时间
                t.column("lastConnectedAt", .datetime)          // 最后连接时间
                t.column("lastStatus", .text)                   // 最后连接状态
            }

            // 创建主机分组表
            try db.create(table: "hostGroup") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("name", .text).notNull()               // 分组名称
                t.column("icon", .text)                         // SF Symbols 图标
                t.column("order", .integer).notNull().defaults(to: 0) // 排序序号
                t.column("createdAt", .datetime).notNull()      // 创建时间
            }

            // 创建索引以加速常用查询
            try db.create(index: "host_hostname", on: "host", columns: ["hostname"])    // 按主机名查找
            try db.create(index: "host_groupId", on: "host", columns: ["groupId"])      // 按分组查找
            try db.create(index: "host_isFavorite", on: "host", columns: ["isFavorite"]) // 收藏筛选
        }

        // ----------------------------------------------------------------
        // v2: 身份认证表 (identity)
        // 对应里程碑 M3，支持密钥文件和 SSH Agent 认证
        // ----------------------------------------------------------------
        migrator.registerMigration("v2_identity") { db in
            // 创建身份认证表，存储认证方式配置
            try db.create(table: "identity") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("type", .text).notNull()               // 认证类型（agent/keyfile/password）
                t.column("keyPathBookmark", .blob)              // Security-Scoped Bookmark 数据
                t.column("keyDisplayName", .text)               // 密钥文件显示名
                t.column("keychainRef", .text)                  // Keychain 引用标识
                t.column("createdAt", .datetime).notNull()      // 创建时间
                t.column("updatedAt", .datetime).notNull()      // 更新时间
            }

            // 创建索引
            try db.create(index: "identity_type", on: "identity", columns: ["type"])         // 按类型筛选
            try db.create(index: "identity_createdAt", on: "identity", columns: ["createdAt"]) // 按时间排序
        }

        // ----------------------------------------------------------------
        // v3: 主机图标字段
        // 为 host 表添加自定义图标名称列
        // ----------------------------------------------------------------
        migrator.registerMigration("v3_host_icon") { db in
            try db.alter(table: "host") { t in
                t.add(column: "iconName", .text)                // SF Symbols 图标名称
            }
        }

        // ----------------------------------------------------------------
        // v4: 主机标签目录表 (hostTag)
        // 建立预定义标签的持久化目录，支持颜色和排序
        // ----------------------------------------------------------------
        migrator.registerMigration("v4_host_tags") { db in
            try db.create(table: "hostTag") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("name", .text).notNull().unique()      // 标签名称（唯一约束）
                t.column("colorHex", .text)                     // 十六进制颜色值
                t.column("order", .integer).notNull().defaults(to: 0) // 排序序号
                t.column("createdAt", .datetime).notNull()      // 创建时间
            }

            try db.create(index: "hostTag_order", on: "hostTag", columns: ["order"]) // 按排序查询
        }

        // ----------------------------------------------------------------
        // v5: 命令片段表 (snippet)
        // 对应里程碑 M4，支持命令模板和 Command Palette
        // ----------------------------------------------------------------
        migrator.registerMigration("v5_snippet") { db in
            try db.create(table: "snippet") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("title", .text).notNull()              // 片段标题
                t.column("body", .text).notNull()               // 命令内容
                t.column("tags", .text).notNull().defaults(to: "[]") // 标签 JSON 数组
                t.column("folder", .text)                       // 文件夹名称
                t.column("order", .integer).notNull().defaults(to: 0) // 排序序号
                t.column("createdAt", .datetime).notNull()      // 创建时间
                t.column("updatedAt", .datetime).notNull()      // 更新时间
                t.column("lastUsedAt", .datetime)               // 最后使用时间
            }

            try db.create(index: "snippet_folder", on: "snippet", columns: ["folder"]) // 按文件夹查询
            try db.create(index: "snippet_order", on: "snippet", columns: ["order"])   // 按排序查询
        }

        // ----------------------------------------------------------------
        // v6: 会话录制表 (sessionRecording)
        // 存储终端会话录制的元数据，实际录制文件存储在磁盘
        // ----------------------------------------------------------------
        migrator.registerMigration("v6_session_recording") { db in
            try db.create(table: "sessionRecording") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("hostId", .text)                       // 关联主机 ID
                t.column("hostAlias", .text).notNull()          // 主机别名快照
                t.column("hostname", .text).notNull()           // 主机地址快照
                t.column("title", .text).notNull().defaults(to: "")  // 录制标题
                t.column("filePath", .text).notNull()           // .cast 文件路径
                t.column("fileSize", .integer).notNull().defaults(to: 0)   // 文件大小
                t.column("duration", .double).notNull().defaults(to: 0)    // 录制时长（秒）
                t.column("terminalCols", .integer).notNull().defaults(to: 80)  // 终端列数
                t.column("terminalRows", .integer).notNull().defaults(to: 24)  // 终端行数
                t.column("isAutoRecorded", .boolean).notNull().defaults(to: false) // 自动录制标记
                t.column("createdAt", .datetime).notNull()      // 创建时间
                t.column("updatedAt", .datetime).notNull()      // 更新时间
            }

            try db.create(index: "sessionRecording_hostId", on: "sessionRecording", columns: ["hostId"])       // 按主机查询
            try db.create(index: "sessionRecording_createdAt", on: "sessionRecording", columns: ["createdAt"]) // 按时间排序
        }

        // ----------------------------------------------------------------
        // v7: SFTP 传输历史表 (sftpTransfer)
        // 记录文件上传/下载的完整历史，包括进度和状态
        // ----------------------------------------------------------------
        migrator.registerMigration("v7_sftp_transfer") { db in
            try db.create(table: "sftpTransfer") { t in
                t.column("id", .text).primaryKey()              // UUID 主键
                t.column("hostId", .text)                       // 关联主机 ID
                t.column("hostAlias", .text).notNull()          // 主机别名快照
                t.column("direction", .text).notNull()          // 传输方向（upload/download）
                t.column("localPath", .text).notNull()          // 本地文件路径
                t.column("remotePath", .text).notNull()         // 远程文件路径
                t.column("fileName", .text).notNull()           // 文件名
                t.column("fileSize", .integer).notNull().defaults(to: 0)         // 文件大小
                t.column("bytesTransferred", .integer).notNull().defaults(to: 0) // 已传输字节
                t.column("status", .text).notNull()             // 传输状态
                t.column("errorMessage", .text)                 // 错误信息
                t.column("createdAt", .datetime).notNull()      // 创建时间
                t.column("completedAt", .datetime)              // 完成时间
            }

            try db.create(index: "sftpTransfer_hostId", on: "sftpTransfer", columns: ["hostId"])       // 按主机查询
            try db.create(index: "sftpTransfer_status", on: "sftpTransfer", columns: ["status"])       // 按状态筛选
            try db.create(index: "sftpTransfer_createdAt", on: "sftpTransfer", columns: ["createdAt"]) // 按时间排序
        }

        // ----------------------------------------------------------------
        // v8: iCloud 同步元数据
        // 为可同步表添加 CloudKit 同步字段，并创建同步变更日志表
        // ----------------------------------------------------------------
        migrator.registerMigration("v8_sync_metadata") { db in
            // 为所有可同步的表添加同步元数据列
            let syncableTables = ["host", "hostGroup", "hostTag", "identity", "snippet"]
            for table in syncableTables {
                try db.alter(table: table) { t in
                    t.add(column: "ckRecordSystemFields", .blob)            // CloudKit 系统字段序列化数据
                    t.add(column: "syncStatus", .text).defaults(to: "pending") // 同步状态（pending/synced/conflict）
                    t.add(column: "localModifiedAt", .datetime)             // 本地修改时间戳
                    t.add(column: "isDeleted", .boolean).defaults(to: false)   // 软删除标记
                }
            }

            // 创建同步变更日志表，记录所有需要上传到 CloudKit 的变更
            try db.create(table: "syncChangeLog") { t in
                t.autoIncrementedPrimaryKey("id")               // 自增主键
                t.column("recordType", .text).notNull()         // CloudKit 记录类型（如 KTHost）
                t.column("recordId", .text).notNull()           // 记录 UUID
                t.column("changeType", .text).notNull()         // 变更类型（insert/update/delete）
                t.column("timestamp", .datetime).notNull()      // 变更发生时间
                t.column("isSynced", .boolean).notNull().defaults(to: false) // 是否已同步到云端
            }

            try db.create(index: "syncChangeLog_isSynced", on: "syncChangeLog", columns: ["isSynced"]) // 快速查找未同步记录
        }

        return migrator
    }

    // MARK: - 同步变更日志

    /// 记录一条同步变更日志
    ///
    /// 仅在用户已登录（iCloud 同步已启用）时才会写入日志。
    /// 每次对可同步表（host/hostGroup/hostTag/identity/snippet）执行 CUD 操作后调用。
    ///
    /// - Parameter recordType: CloudKit 记录类型标识（如 "KTHost"、"KTSnippet"）
    /// - Parameter recordId: 被修改记录的 UUID 字符串
    /// - Parameter changeType: 变更类型（"insert" / "update" / "delete"）
    func logSyncChange(recordType: String, recordId: String, changeType: String) {
        // 未登录时跳过日志记录，避免无意义的写入
        guard AuthState.shared.isLoggedIn else { return }
        try? write { db in
            try db.execute(
                sql: """
                    INSERT INTO syncChangeLog (recordType, recordId, changeType, timestamp, isSynced)
                    VALUES (?, ?, ?, ?, 0)
                    """,
                arguments: [recordType, recordId, changeType, Date()]
            )
        }
    }

    /// 获取所有未同步到 CloudKit 的变更记录
    ///
    /// 按 id 升序返回，确保变更按发生顺序处理。
    ///
    /// - Returns: 未同步变更的元组数组，包含日志 ID、记录类型、记录 ID 和变更类型
    /// - Throws: 数据库读取错误
    func getUnsyncedChanges() throws -> [(id: Int64, recordType: String, recordId: String, changeType: String)] {
        try read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, recordType, recordId, changeType
                FROM syncChangeLog
                WHERE isSynced = 0
                ORDER BY id ASC
                """)
            return rows.map {
                (id: $0["id"], recordType: $0["recordType"], recordId: $0["recordId"], changeType: $0["changeType"])
            }
        }
    }

    /// 将指定的变更记录标记为已同步
    ///
    /// 在 CloudKit 同步引擎成功上传变更后调用。
    ///
    /// - Parameter ids: 需要标记为已同步的日志 ID 数组
    /// - Throws: 数据库写入错误
    func markChangesSynced(ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try write { db in
            // 使用 IN 子句批量更新，避免逐条执行
            let placeholders = ids.map { _ in "?" }.joined(separator: ",")
            try db.execute(
                sql: "UPDATE syncChangeLog SET isSynced = 1 WHERE id IN (\(placeholders))",
                arguments: StatementArguments(ids.map { DatabaseValue(value: $0) })
            )
        }
    }

    // MARK: - 数据库访问

    /// 执行数据库只读操作
    ///
    /// 所有读取操作在 GRDB 的读快照中执行，保证数据一致性。
    ///
    /// - Parameter block: 在数据库连接上执行的只读闭包
    /// - Returns: 闭包的返回值
    /// - Throws: 数据库读取错误
    func read<T>(_ block: (Database) throws -> T) throws -> T {
        try dbQueue.read(block)
    }

    /// 执行数据库写入操作
    ///
    /// 写入操作在独占事务中执行，保证原子性。
    /// 同一时间只有一个写入操作可以执行（由 DatabaseQueue 保证）。
    ///
    /// - Parameter block: 在数据库连接上执行的写入闭包
    /// - Returns: 闭包的返回值
    /// - Throws: 数据库写入错误
    func write<T>(_ block: (Database) throws -> T) throws -> T {
        try dbQueue.write(block)
    }
}
