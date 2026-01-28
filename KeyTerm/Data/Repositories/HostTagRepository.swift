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

    /// Get all tags ordered by order field
    func getAll() throws -> [HostTag] {
        try database.read { db in
            try HostTagRecord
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
        try database.write { db in
            try HostTagRecord(from: tag).save(db)
        }
    }

    /// Delete a tag
    func delete(_ tag: HostTag) throws {
        try database.write { db in
            _ = try HostTagRecord
                .filter(Column("id") == tag.id.uuidString)
                .deleteAll(db)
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
