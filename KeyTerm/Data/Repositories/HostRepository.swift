//
//  HostRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation
import GRDB

// MARK: - Database Record

/// Database record for Host (internal use only)
struct HostRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "host"

    var id: String
    var alias: String
    var hostname: String
    var user: String?
    var port: Int
    var groupId: String?
    var tags: String  // JSON encoded array
    var notes: String?
    var isFavorite: Bool
    var proxyJump: String?
    var identityId: String?
    var extraOptions: String?
    var iconName: String?
    var createdAt: Date
    var updatedAt: Date
    var lastConnectedAt: Date?
    var lastStatus: String?

    // Sync metadata
    var ckRecordSystemFields: Data?
    var syncStatus: String?
    var localModifiedAt: Date?
    var isDeleted: Bool?

    // Convert from Host model
    init(from host: Host) {
        self.id = host.id.uuidString
        self.alias = host.alias
        self.hostname = host.hostname
        self.user = host.user
        self.port = host.port
        self.groupId = host.groupId?.uuidString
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

    // Convert to Host model
    func toHost() -> Host {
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

// MARK: - Repository

/// Repository for Host data access
final class HostRepository: Sendable {
    static let shared = HostRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Get all hosts (excluding soft-deleted)
    func getAll() throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// Get host by ID
    func get(id: UUID) throws -> Host? {
        try database.read { db in
            try HostRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toHost()
        }
    }

    /// Save (insert or update) a host
    func save(_ host: Host) throws {
        var updatedHost = host
        updatedHost.updatedAt = Date()

        let isNew = try database.read { db in
            try HostRecord.filter(Column("id") == host.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = HostRecord(from: updatedHost)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        database.logSyncChange(
            recordType: "KTHost",
            recordId: host.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// Delete a host
    func delete(_ host: Host) throws {
        if AuthState.shared.isLoggedIn {
            // Soft delete when logged in
            try database.write { db in
                try db.execute(
                    sql: "UPDATE host SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), host.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTHost", recordId: host.id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try HostRecord
                    .filter(Column("id") == host.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// Delete host by ID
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

    // MARK: - Queries

    /// Get favorite hosts
    func getFavorites() throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("isFavorite") == true)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// Get recent hosts (ordered by last connected)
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

    /// Get hosts in a group
    func getByGroup(groupId: UUID) throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("groupId") == groupId.uuidString)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// Search hosts by keyword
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

    /// Update last connected time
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

    /// Toggle favorite status
    func toggleFavorite(_ host: Host) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE host SET isFavorite = NOT isFavorite, updatedAt = ? WHERE id = ?",
                arguments: [Date(), host.id.uuidString]
            )
        }
    }

    /// Get hosts using a specific identity
    func getByIdentity(identityId: UUID) throws -> [Host] {
        try database.read { db in
            try HostRecord
                .filter(Column("identityId") == identityId.uuidString)
                .order(Column("alias").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toHost() }
        }
    }

    /// Get host count
    func count() throws -> Int {
        try database.read { db in
            try HostRecord.fetchCount(db)
        }
    }
}
