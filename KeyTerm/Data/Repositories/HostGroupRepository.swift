//
//  HostGroupRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import Foundation
import GRDB

// MARK: - Database Record

struct HostGroupRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "hostGroup"

    var id: String
    var name: String
    var icon: String?
    var order: Int
    var createdAt: Date

    // Sync metadata
    var ckRecordSystemFields: Data?
    var syncStatus: String?
    var localModifiedAt: Date?
    var isDeleted: Bool?

    init(from group: HostGroup) {
        self.id = group.id.uuidString
        self.name = group.name
        self.icon = group.icon
        self.order = group.order
        self.createdAt = group.createdAt
    }

    func toGroup() -> HostGroup {
        HostGroup(
            id: UUID(uuidString: id) ?? UUID(),
            name: name,
            icon: icon,
            order: order,
            createdAt: createdAt
        )
    }
}

// MARK: - Repository

final class HostGroupRepository: Sendable {
    static let shared = HostGroupRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Get all groups (excluding soft-deleted)
    func getAll() throws -> [HostGroup] {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order").asc, Column("name").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toGroup() }
        }
    }

    /// Get group by ID
    func get(id: UUID) throws -> HostGroup? {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toGroup()
        }
    }

    /// Save (insert or update) a group
    func save(_ group: HostGroup) throws {
        let isNew = try database.read { db in
            try HostGroupRecord.filter(Column("id") == group.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = HostGroupRecord(from: group)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        database.logSyncChange(
            recordType: "KTHostGroup",
            recordId: group.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// Delete a group
    func delete(_ group: HostGroup) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostGroup SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), group.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostGroup", recordId: group.id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostGroupRecord
                    .filter(Column("id") == group.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// Delete group by ID
    func delete(id: UUID) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE hostGroup SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHostGroup", recordId: id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostGroupRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// Get group count
    func count() throws -> Int {
        try database.read { db in
            try HostGroupRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .fetchCount(db)
        }
    }

    /// Get next order value
    func nextOrder() throws -> Int {
        try database.read { db in
            let maxOrder = try Int.fetchOne(db, sql: "SELECT MAX(\"order\") FROM hostGroup") ?? -1
            return maxOrder + 1
        }
    }
}
