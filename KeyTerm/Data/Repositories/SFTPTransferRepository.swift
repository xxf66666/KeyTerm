//
//  SFTPTransferRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// SFTP 传输数据仓库 (SFTPTransferRepository)
// 提供 SFTPTransfer 模型的 CRUD 操作、状态管理、进度更新和历史查询。
// 内部使用 SFTPTransferRecord 进行 GRDB ORM 映射。
//
// 记录转换：SFTPTransfer（领域模型）⇄ SFTPTransferRecord（数据库记录）
// - UUID ↔ String
// - SFTPDirection ↔ String（使用 rawValue）
// - SFTPTransferStatus ↔ String（使用 rawValue）
//
// 状态管理方法：
// - updateProgress(): 更新已传输字节数，状态设为 inProgress
// - markCompleted(): 标记完成，设置完成时间，已传输字节等于文件大小
// - markFailed(): 标记失败，记录错误信息
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// SFTPTransfer 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `SFTPTransfer` 领域模型与 SQLite 数据库之间的转换。
/// 枚举类型（SFTPDirection、SFTPTransferStatus）使用 rawValue 字符串存储。
///
/// - Note: 仅供 `SFTPTransferRepository` 内部使用。
struct SFTPTransferRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "sftpTransfer"

    /// 传输 ID（UUID 字符串）
    var id: String
    /// 关联主机 ID（UUID 字符串）
    var hostId: String?
    /// 主机别名快照
    var hostAlias: String
    /// 传输方向（upload/download 的 rawValue）
    var direction: String
    /// 本地文件路径
    var localPath: String
    /// 远程文件路径
    var remotePath: String
    /// 文件名
    var fileName: String
    /// 文件总大小（字节）
    var fileSize: Int64
    /// 已传输字节数
    var bytesTransferred: Int64
    /// 传输状态（queued/inProgress/completed/failed/cancelled 的 rawValue）
    var status: String
    /// 错误信息
    var errorMessage: String?
    /// 创建时间
    var createdAt: Date
    /// 完成时间
    var completedAt: Date?

    /// 从 SFTPTransfer 领域模型构造数据库记录
    ///
    /// 枚举字段使用 rawValue 转换为字符串。
    ///
    /// - Parameter transfer: 源领域模型
    init(from transfer: SFTPTransfer) {
        self.id = transfer.id.uuidString
        self.hostId = transfer.hostId?.uuidString
        self.hostAlias = transfer.hostAlias
        self.direction = transfer.direction.rawValue
        self.localPath = transfer.localPath
        self.remotePath = transfer.remotePath
        self.fileName = transfer.fileName
        self.fileSize = transfer.fileSize
        self.bytesTransferred = transfer.bytesTransferred
        self.status = transfer.status.rawValue
        self.errorMessage = transfer.errorMessage
        self.createdAt = transfer.createdAt
        self.completedAt = transfer.completedAt
    }

    /// 将数据库记录转换为 SFTPTransfer 领域模型
    ///
    /// 枚举解析失败时使用默认值：direction 默认 .download，status 默认 .queued。
    ///
    /// - Returns: SFTPTransfer 实例
    func toTransfer() -> SFTPTransfer {
        SFTPTransfer(
            id: UUID(uuidString: id) ?? UUID(),
            hostId: hostId.flatMap { UUID(uuidString: $0) },
            hostAlias: hostAlias,
            direction: SFTPDirection(rawValue: direction) ?? .download,
            localPath: localPath,
            remotePath: remotePath,
            fileName: fileName,
            fileSize: fileSize,
            bytesTransferred: bytesTransferred,
            status: SFTPTransferStatus(rawValue: status) ?? .queued,
            errorMessage: errorMessage,
            createdAt: createdAt,
            completedAt: completedAt
        )
    }
}

// MARK: - 数据仓库

/// SFTP 传输数据仓库
///
/// 提供 `SFTPTransfer` 模型的完整数据访问层，包括 CRUD 操作、
/// 传输状态管理（进度更新、完成标记、失败标记）和历史查询。
///
/// - SeeAlso: `SFTPTransfer`、`SFTPTransferRecord`、`AppDatabase`
final class SFTPTransferRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = SFTPTransferRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化传输仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有传输记录
    ///
    /// 按创建时间降序排列。
    ///
    /// - Returns: 传输记录数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    /// 根据 ID 获取单个传输记录
    ///
    /// - Parameter id: 传输 UUID
    /// - Returns: 匹配的传输记录，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> SFTPTransfer? {
        try database.read { db in
            try SFTPTransferRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toTransfer()
        }
    }

    /// 保存传输记录（插入或更新）
    ///
    /// - Parameter transfer: 要保存的传输记录
    /// - Throws: 数据库写入错误
    func save(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            try SFTPTransferRecord(from: transfer).save(db)
        }
    }

    /// 删除传输记录
    ///
    /// - Parameter transfer: 要删除的传输记录
    /// - Throws: 数据库写入错误
    func delete(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            _ = try SFTPTransferRecord
                .filter(Column("id") == transfer.id.uuidString)
                .deleteAll(db)
        }
    }

    // MARK: - 查询操作

    /// 获取指定主机的所有传输记录
    ///
    /// - Parameter hostId: 主机 UUID
    /// - Returns: 该主机的传输记录数组，按时间降序
    /// - Throws: 数据库读取错误
    func getByHost(hostId: UUID) throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .filter(Column("hostId") == hostId.uuidString)
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    /// 获取正在进行中的传输（排队中和传输中）
    ///
    /// 按创建时间升序排列（先创建的先处理，FIFO 顺序）。
    ///
    /// - Returns: 活跃传输记录数组
    /// - Throws: 数据库读取错误
    func getActive() throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .filter(Column("status") == SFTPTransferStatus.inProgress.rawValue ||
                        Column("status") == SFTPTransferStatus.queued.rawValue)
                .order(Column("createdAt"))
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    /// 获取最近的传输记录
    ///
    /// - Parameter limit: 返回数量上限，默认 50
    /// - Returns: 最近的传输记录数组，按时间降序
    /// - Throws: 数据库读取错误
    func getRecent(limit: Int = 50) throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .order(Column("createdAt").desc)
                .limit(limit)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    // MARK: - 状态管理

    /// 更新传输进度
    ///
    /// 同时将状态设为 inProgress，表示传输正在进行。
    ///
    /// - Parameter transfer: 目标传输记录
    /// - Parameter bytesTransferred: 当前已传输的字节数
    /// - Throws: 数据库写入错误
    func updateProgress(_ transfer: SFTPTransfer, bytesTransferred: Int64) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET bytesTransferred = ?, status = ? WHERE id = ?",
                arguments: [bytesTransferred, SFTPTransferStatus.inProgress.rawValue, transfer.id.uuidString]
            )
        }
    }

    /// 标记传输为已完成
    ///
    /// 将状态设为 completed，设置完成时间，并将已传输字节数等于文件大小。
    ///
    /// - Parameter transfer: 目标传输记录
    /// - Throws: 数据库写入错误
    func markCompleted(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET status = ?, completedAt = ?, bytesTransferred = fileSize WHERE id = ?",
                arguments: [SFTPTransferStatus.completed.rawValue, Date(), transfer.id.uuidString]
            )
        }
    }

    /// 标记传输为失败
    ///
    /// 将状态设为 failed，记录错误信息和完成时间。
    ///
    /// - Parameter transfer: 目标传输记录
    /// - Parameter error: 错误描述信息
    /// - Throws: 数据库写入错误
    func markFailed(_ transfer: SFTPTransfer, error: String) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET status = ?, errorMessage = ?, completedAt = ? WHERE id = ?",
                arguments: [SFTPTransferStatus.failed.rawValue, error, Date(), transfer.id.uuidString]
            )
        }
    }

    /// 获取传输记录总数
    ///
    /// - Returns: 数据库中的传输记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try SFTPTransferRecord.fetchCount(db)
        }
    }
}
