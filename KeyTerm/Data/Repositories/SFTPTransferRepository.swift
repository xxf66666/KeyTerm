//
//  SFTPTransferRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation
import GRDB

// MARK: - Database Record

struct SFTPTransferRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "sftpTransfer"

    var id: String
    var hostId: String?
    var hostAlias: String
    var direction: String
    var localPath: String
    var remotePath: String
    var fileName: String
    var fileSize: Int64
    var bytesTransferred: Int64
    var status: String
    var errorMessage: String?
    var createdAt: Date
    var completedAt: Date?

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

// MARK: - Repository

final class SFTPTransferRepository: Sendable {
    static let shared = SFTPTransferRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD

    func getAll() throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    func get(id: UUID) throws -> SFTPTransfer? {
        try database.read { db in
            try SFTPTransferRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toTransfer()
        }
    }

    func save(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            try SFTPTransferRecord(from: transfer).save(db)
        }
    }

    func delete(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            _ = try SFTPTransferRecord
                .filter(Column("id") == transfer.id.uuidString)
                .deleteAll(db)
        }
    }

    // MARK: - Queries

    func getByHost(hostId: UUID) throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .filter(Column("hostId") == hostId.uuidString)
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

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

    func getRecent(limit: Int = 50) throws -> [SFTPTransfer] {
        try database.read { db in
            try SFTPTransferRecord
                .order(Column("createdAt").desc)
                .limit(limit)
                .fetchAll(db)
                .map { $0.toTransfer() }
        }
    }

    func updateProgress(_ transfer: SFTPTransfer, bytesTransferred: Int64) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET bytesTransferred = ?, status = ? WHERE id = ?",
                arguments: [bytesTransferred, SFTPTransferStatus.inProgress.rawValue, transfer.id.uuidString]
            )
        }
    }

    func markCompleted(_ transfer: SFTPTransfer) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET status = ?, completedAt = ?, bytesTransferred = fileSize WHERE id = ?",
                arguments: [SFTPTransferStatus.completed.rawValue, Date(), transfer.id.uuidString]
            )
        }
    }

    func markFailed(_ transfer: SFTPTransfer, error: String) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sftpTransfer SET status = ?, errorMessage = ?, completedAt = ? WHERE id = ?",
                arguments: [SFTPTransferStatus.failed.rawValue, error, Date(), transfer.id.uuidString]
            )
        }
    }

    func count() throws -> Int {
        try database.read { db in
            try SFTPTransferRecord.fetchCount(db)
        }
    }
}
