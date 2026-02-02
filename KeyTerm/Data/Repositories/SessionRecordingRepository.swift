//
//  SessionRecordingRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// 会话录制数据仓库 (SessionRecordingRepository)
// 提供 SessionRecording 模型的 CRUD 操作、主机关联查询、搜索、
// 录制时长/文件大小更新，以及磁盘文件管理功能。
// 内部使用 SessionRecordingRecord 进行 GRDB ORM 映射。
//
// 记录转换：SessionRecording（领域模型）⇄ SessionRecordingRecord（数据库记录）
// - UUID ↔ String
// - TimeInterval ↔ Double
//
// 磁盘管理：
// - 录制文件存储在 ~/Library/Application Support/KeyTerm/Recordings/
// - 删除录制记录时同时删除关联的 .cast 文件
// - totalDiskUsage() 统计所有录制文件占用的磁盘空间
// ============================================================================

import Foundation
import GRDB

// MARK: - 数据库记录

/// SessionRecording 数据库记录
///
/// GRDB 的 ORM 映射层，负责 `SessionRecording` 领域模型与 SQLite 数据库之间的转换。
///
/// - Note: 仅供 `SessionRecordingRepository` 内部使用。
struct SessionRecordingRecord: Codable, FetchableRecord, PersistableRecord {
    /// 对应数据库表名
    static let databaseTableName = "sessionRecording"

    /// 录制 ID（UUID 字符串）
    var id: String
    /// 关联主机 ID（UUID 字符串）
    var hostId: String?
    /// 主机别名快照
    var hostAlias: String
    /// 主机地址快照
    var hostname: String
    /// 录制标题
    var title: String
    /// .cast 文件路径
    var filePath: String
    /// 文件大小（字节）
    var fileSize: Int64
    /// 录制时长（秒，Double 类型对应数据库 REAL）
    var duration: Double
    /// 终端列数
    var terminalCols: Int
    /// 终端行数
    var terminalRows: Int
    /// 是否为自动录制
    var isAutoRecorded: Bool
    /// 创建时间
    var createdAt: Date
    /// 更新时间
    var updatedAt: Date

    /// 从 SessionRecording 领域模型构造数据库记录
    ///
    /// - Parameter recording: 源领域模型
    init(from recording: SessionRecording) {
        self.id = recording.id.uuidString
        self.hostId = recording.hostId?.uuidString
        self.hostAlias = recording.hostAlias
        self.hostname = recording.hostname
        self.title = recording.title
        self.filePath = recording.filePath
        self.fileSize = recording.fileSize
        self.duration = recording.duration
        self.terminalCols = recording.terminalCols
        self.terminalRows = recording.terminalRows
        self.isAutoRecorded = recording.isAutoRecorded
        self.createdAt = recording.createdAt
        self.updatedAt = recording.updatedAt
    }

    /// 将数据库记录转换为 SessionRecording 领域模型
    ///
    /// - Returns: SessionRecording 实例
    func toRecording() -> SessionRecording {
        SessionRecording(
            id: UUID(uuidString: id) ?? UUID(),
            hostId: hostId.flatMap { UUID(uuidString: $0) },
            hostAlias: hostAlias,
            hostname: hostname,
            title: title,
            filePath: filePath,
            fileSize: fileSize,
            duration: duration,
            terminalCols: terminalCols,
            terminalRows: terminalRows,
            isAutoRecorded: isAutoRecorded,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

// MARK: - 数据仓库

/// 会话录制数据仓库
///
/// 提供 `SessionRecording` 模型的完整数据访问层，包括 CRUD 操作、
/// 关联查询、搜索和磁盘文件管理。删除时会同步清理磁盘上的录制文件。
///
/// - SeeAlso: `SessionRecording`、`SessionRecordingRecord`、`AppDatabase`
final class SessionRecordingRepository: Sendable {
    /// 全局共享实例（单例）
    static let shared = SessionRecordingRepository()

    /// 数据库实例引用
    private let database: AppDatabase

    /// 初始化录制仓库
    ///
    /// - Parameter database: 数据库实例，默认使用全局共享实例
    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD 操作

    /// 获取所有录制记录
    ///
    /// 按创建时间降序排列（最新录制的排在前面）。
    ///
    /// - Returns: 录制记录数组
    /// - Throws: 数据库读取错误
    func getAll() throws -> [SessionRecording] {
        try database.read { db in
            try SessionRecordingRecord
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toRecording() }
        }
    }

    /// 根据 ID 获取单个录制记录
    ///
    /// - Parameter id: 录制 UUID
    /// - Returns: 匹配的录制记录，未找到时返回 nil
    /// - Throws: 数据库读取错误
    func get(id: UUID) throws -> SessionRecording? {
        try database.read { db in
            try SessionRecordingRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toRecording()
        }
    }

    /// 保存录制记录（插入或更新）
    ///
    /// 自动更新 updatedAt 时间戳。
    ///
    /// - Parameter recording: 要保存的录制记录
    /// - Throws: 数据库写入错误
    func save(_ recording: SessionRecording) throws {
        var updated = recording
        updated.updatedAt = Date()
        try database.write { db in
            try SessionRecordingRecord(from: updated).save(db)
        }
    }

    /// 删除录制记录
    ///
    /// 同时删除关联的 .cast 录制文件。文件删除失败不会影响数据库操作。
    ///
    /// - Parameter recording: 要删除的录制记录
    /// - Throws: 数据库写入错误
    func delete(_ recording: SessionRecording) throws {
        // 先删除磁盘上的录制文件
        let fileURL = URL(fileURLWithPath: recording.filePath)
        try? FileManager.default.removeItem(at: fileURL)

        // 再删除数据库记录
        try database.write { db in
            _ = try SessionRecordingRecord
                .filter(Column("id") == recording.id.uuidString)
                .deleteAll(db)
        }
    }

    /// 根据 ID 删除录制记录
    ///
    /// 内部会先查询完整记录以获取文件路径，然后执行删除。
    ///
    /// - Parameter id: 录制 UUID
    /// - Throws: 数据库读写错误
    func delete(id: UUID) throws {
        if let recording = try get(id: id) {
            try delete(recording)
        }
    }

    // MARK: - 查询操作

    /// 获取指定主机的所有录制记录
    ///
    /// - Parameter hostId: 主机 UUID
    /// - Returns: 该主机的录制记录数组，按时间降序
    /// - Throws: 数据库读取错误
    func getByHost(hostId: UUID) throws -> [SessionRecording] {
        try database.read { db in
            try SessionRecordingRecord
                .filter(Column("hostId") == hostId.uuidString)
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toRecording() }
        }
    }

    /// 按关键词搜索录制记录
    ///
    /// 在标题、主机别名和主机地址字段中进行模糊匹配。
    ///
    /// - Parameter keyword: 搜索关键词
    /// - Returns: 匹配的录制记录数组
    /// - Throws: 数据库读取错误
    func search(keyword: String) throws -> [SessionRecording] {
        let pattern = "%\(keyword)%"
        return try database.read { db in
            try SessionRecordingRecord
                .filter(
                    Column("title").like(pattern) ||
                    Column("hostAlias").like(pattern) ||
                    Column("hostname").like(pattern)
                )
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toRecording() }
        }
    }

    /// 更新录制的时长和文件大小
    ///
    /// 在录制结束时调用，使用原始 SQL 更新以提高效率。
    ///
    /// - Parameter recording: 目标录制记录
    /// - Parameter duration: 实际录制时长（秒）
    /// - Parameter fileSize: 最终文件大小（字节）
    /// - Throws: 数据库写入错误
    func updateDuration(_ recording: SessionRecording, duration: TimeInterval, fileSize: Int64) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sessionRecording SET duration = ?, fileSize = ?, updatedAt = ? WHERE id = ?",
                arguments: [duration, fileSize, Date(), recording.id.uuidString]
            )
        }
    }

    /// 获取录制记录总数
    ///
    /// - Returns: 数据库中的录制记录数
    /// - Throws: 数据库读取错误
    func count() throws -> Int {
        try database.read { db in
            try SessionRecordingRecord.fetchCount(db)
        }
    }

    /// 计算所有录制文件的总磁盘占用
    ///
    /// 使用 SQL SUM 聚合函数，高效计算总大小。
    ///
    /// - Returns: 总占用字节数
    /// - Throws: 数据库读取错误
    func totalDiskUsage() throws -> Int64 {
        try database.read { db in
            try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(fileSize), 0) FROM sessionRecording") ?? 0
        }
    }

    // MARK: - 磁盘管理

    /// 录制文件存储目录
    ///
    /// 位于 `~/Library/Application Support/KeyTerm/Recordings/`，
    /// 首次访问时自动创建目录。
    static var recordingsDirectory: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let dir = appSupport
            .appendingPathComponent("KeyTerm", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        // 确保目录存在
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 为新录制生成文件路径
    ///
    /// 使用录制 ID（UUID）作为文件名，扩展名为 `.cast`（asciinema 格式）。
    ///
    /// - Parameter id: 录制 UUID
    /// - Returns: 完整的文件路径字符串
    static func newRecordingPath(id: UUID) -> String {
        recordingsDirectory
            .appendingPathComponent("\(id.uuidString).cast")
            .path
    }
}
