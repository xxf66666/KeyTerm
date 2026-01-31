//
//  SessionRecordingRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation
import GRDB

// MARK: - Database Record

struct SessionRecordingRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "sessionRecording"

    var id: String
    var hostId: String?
    var hostAlias: String
    var hostname: String
    var title: String
    var filePath: String
    var fileSize: Int64
    var duration: Double
    var terminalCols: Int
    var terminalRows: Int
    var isAutoRecorded: Bool
    var createdAt: Date
    var updatedAt: Date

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

// MARK: - Repository

final class SessionRecordingRepository: Sendable {
    static let shared = SessionRecordingRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD

    func getAll() throws -> [SessionRecording] {
        try database.read { db in
            try SessionRecordingRecord
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toRecording() }
        }
    }

    func get(id: UUID) throws -> SessionRecording? {
        try database.read { db in
            try SessionRecordingRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toRecording()
        }
    }

    func save(_ recording: SessionRecording) throws {
        var updated = recording
        updated.updatedAt = Date()
        try database.write { db in
            try SessionRecordingRecord(from: updated).save(db)
        }
    }

    func delete(_ recording: SessionRecording) throws {
        // Delete file
        let fileURL = URL(fileURLWithPath: recording.filePath)
        try? FileManager.default.removeItem(at: fileURL)

        try database.write { db in
            _ = try SessionRecordingRecord
                .filter(Column("id") == recording.id.uuidString)
                .deleteAll(db)
        }
    }

    func delete(id: UUID) throws {
        if let recording = try get(id: id) {
            try delete(recording)
        }
    }

    // MARK: - Queries

    func getByHost(hostId: UUID) throws -> [SessionRecording] {
        try database.read { db in
            try SessionRecordingRecord
                .filter(Column("hostId") == hostId.uuidString)
                .order(Column("createdAt").desc)
                .fetchAll(db)
                .map { $0.toRecording() }
        }
    }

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

    func updateDuration(_ recording: SessionRecording, duration: TimeInterval, fileSize: Int64) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE sessionRecording SET duration = ?, fileSize = ?, updatedAt = ? WHERE id = ?",
                arguments: [duration, fileSize, Date(), recording.id.uuidString]
            )
        }
    }

    func count() throws -> Int {
        try database.read { db in
            try SessionRecordingRecord.fetchCount(db)
        }
    }

    /// Total disk usage of all recordings
    func totalDiskUsage() throws -> Int64 {
        try database.read { db in
            try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(fileSize), 0) FROM sessionRecording") ?? 0
        }
    }

    // MARK: - Disk Management

    /// Recordings directory
    static var recordingsDirectory: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let dir = appSupport
            .appendingPathComponent("KeyTerm", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Generate file path for a new recording
    static func newRecordingPath(id: UUID) -> String {
        recordingsDirectory
            .appendingPathComponent("\(id.uuidString).cast")
            .path
    }
}
