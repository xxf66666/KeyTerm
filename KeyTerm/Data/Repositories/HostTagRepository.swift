//
//  HostTagRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import Foundation
import GRDB

// MARK: - Database Record

struct HostTagRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "hostTag"

    var id: String
    var name: String
    var colorHex: String?
    var order: Int
    var createdAt: Date

    // Sync metadata
    var ckRecordSystemFields: Data?
    var syncStatus: String?
    var localModifiedAt: Date?
    var isDeleted: Bool?

    init(from tag: HostTag) {
        self.id = tag.id.uuidString
        self.name = tag.name
        self.colorHex = tag.colorHex
        self.order = tag.order
        self.createdAt = tag.createdAt
    }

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

// MARK: - Repository

final class HostTagRepository: Sendable {
    static let shared = HostTagRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Get all tags ordered by order field (excluding soft-deleted)
    func getAll() throws -> [HostTag] {
        try database.read { db in
            try HostTagRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order").asc, Column("name").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toTag() }
        }
    }

    /// Get tag by ID
    func get(id: UUID) throws -> HostTag? {
        try database.read { db in
            try HostTagRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toTag()
        }
    }

    /// Get tag by name
    func get(name: String) throws -> HostTag? {
        try database.read { db in
            try HostTagRecord
                .filter(Column("name") == name)
                .fetchOne(db)?
                .toTag()
        }
    }

    /// Save (insert or update) a tag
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

        database.logSyncChange(
            recordType: "KTHostTag",
            recordId: tag.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// Delete a tag
    func delete(_ tag: HostTag) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostTag SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), tag.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostTag", recordId: tag.id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostTagRecord
                    .filter(Column("id") == tag.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// Get tag count
    func count() throws -> Int {
        try database.read { db in
            try HostTagRecord.fetchCount(db)
        }
    }

    /// Initialize default tags if none exist
    func initializeDefaultsIfNeeded() throws {
        let count = try count()
        if count == 0 {
            for tag in HostTag.defaults {
                try save(tag)
            }
        }
    }

    /// Get next order value
    func nextOrder() throws -> Int {
        try database.read { db in
            let maxOrder = try Int.fetchOne(db, sql: "SELECT MAX(\"order\") FROM hostTag") ?? -1
            return maxOrder + 1
        }
    }
}
