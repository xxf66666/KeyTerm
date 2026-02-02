//
//  IdentityRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import Foundation
import GRDB

// MARK: - Database Record

/// Database record for Identity
struct IdentityRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "identity"

    var id: String
    var type: String
    var keyPathBookmark: Data?
    var keyDisplayName: String?
    var keychainRef: String?
    var createdAt: Date
    var updatedAt: Date

    // Sync metadata
    var ckRecordSystemFields: Data?
    var syncStatus: String?
    var localModifiedAt: Date?
    var isDeleted: Bool?

    /// Initialize from Identity domain model
    init(from identity: Identity) {
        self.id = identity.id.uuidString
        self.type = identity.type.rawValue
        self.keyPathBookmark = identity.keyPathBookmark
        self.keyDisplayName = identity.keyDisplayName
        self.keychainRef = identity.keychainRef
        self.createdAt = identity.createdAt
        self.updatedAt = identity.updatedAt
    }

    /// Convert to Identity domain model
    func toIdentity() -> Identity {
        Identity(
            id: UUID(uuidString: id) ?? UUID(),
            type: Identity.IdentityType(rawValue: type) ?? .password,
            keyPathBookmark: keyPathBookmark,
            keyDisplayName: keyDisplayName,
            keychainRef: keychainRef,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

// MARK: - Repository

/// Repository for managing Identity data
final class IdentityRepository: Sendable {
    static let shared = IdentityRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Get all identities (excluding soft-deleted)
    func getAll() throws -> [Identity] {
        try database.read { db in
            let records = try IdentityRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("createdAt").desc)
                .fetchAll(db)
            return records.map { $0.toIdentity() }
        }
    }

    /// Get identity by ID
    func get(id: UUID) throws -> Identity? {
        try database.read { db in
            guard let record = try IdentityRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db) else {
                return nil
            }
            return record.toIdentity()
        }
    }

    /// Save (insert or update) an identity
    func save(_ identity: Identity) throws {
        var mutableIdentity = identity
        mutableIdentity.updatedAt = Date()

        try database.write { db in
            let record = IdentityRecord(from: mutableIdentity)
            try record.insert(db)
        }
    }

    /// Update an identity
    func update(_ identity: Identity) throws {
        var mutableIdentity = identity
        mutableIdentity.updatedAt = Date()

        try database.write { db in
            let record = IdentityRecord(from: mutableIdentity)
            try record.update(db)
        }
    }

    /// Delete an identity
    func delete(_ identity: Identity) throws {
        _ = try database.write { db in
            try IdentityRecord
                .filter(Column("id") == identity.id.uuidString)
                .deleteAll(db)
        }
    }

    /// Delete identity by ID
    func delete(id: UUID) throws {
        _ = try database.write { db in
            try IdentityRecord
                .filter(Column("id") == id.uuidString)
                .deleteAll(db)
        }
    }

    // MARK: - Queries

    /// Get identities by type
    func getByType(_ type: Identity.IdentityType) throws -> [Identity] {
        try database.read { db in
            let records = try IdentityRecord
                .filter(Column("type") == type.rawValue)
                .order(Column("createdAt").desc)
                .fetchAll(db)
            return records.map { $0.toIdentity() }
        }
    }

    /// Get keyfile identities
    func getKeyfiles() throws -> [Identity] {
        try getByType(.keyfile)
    }

    /// Count all identities
    func count() throws -> Int {
        try database.read { db in
            try IdentityRecord.fetchCount(db)
        }
    }

    // MARK: - Path Resolution

    /// Resolve the actual file path for a keyfile identity
    /// - Parameter identity: The identity to resolve
    /// - Returns: The resolved file URL, or nil if not applicable or invalid
    func resolvePath(for identity: Identity) throws -> URL? {
        guard identity.type == .keyfile else {
            return nil
        }

        guard let bookmark = identity.keyPathBookmark else {
            return nil
        }

        return try BookmarkManager.shared.resolveBookmark(bookmark)
    }

    /// Get the display path for an identity
    /// - Parameter identity: The identity
    /// - Returns: A human-readable path or description
    func displayPath(for identity: Identity) -> String? {
        switch identity.type {
        case .keyfile:
            if let bookmark = identity.keyPathBookmark {
                return BookmarkManager.shared.filePath(from: bookmark)
            }
            return identity.keyDisplayName

        case .agent:
            return "SSH Agent"

        case .password:
            return "Password"
        }
    }

    /// Validate that an identity's keyfile is still accessible
    /// - Parameter identity: The identity to validate
    /// - Returns: true if valid and accessible, false otherwise
    func validateKeyfile(for identity: Identity) -> Bool {
        guard identity.type == .keyfile,
              let bookmark = identity.keyPathBookmark else {
            return false
        }

        return BookmarkManager.shared.validateBookmark(bookmark)
    }

    /// Find a keyfile identity that matches the given path
    func findKeyfileIdentity(matchingPath path: String) throws -> Identity? {
        let identities = try getKeyfiles()
        for identity in identities {
            guard let bookmark = identity.keyPathBookmark,
                  let identityPath = BookmarkManager.shared.filePath(from: bookmark) else {
                continue
            }
            if identityPath == path {
                return identity
            }
        }
        return nil
    }

    // MARK: - Batch Operations

    /// Delete all identities (use with caution)
    func deleteAll() throws {
        _ = try database.write { db in
            try IdentityRecord.deleteAll(db)
        }
    }

    /// Find identities referenced by hosts
    /// - Returns: Array of identity IDs that are in use
    func findReferencedIdentities() throws -> [UUID] {
        try database.read { db in
            let sql = """
                SELECT DISTINCT identityId
                FROM host
                WHERE identityId IS NOT NULL
                """

            let ids = try String.fetchAll(db, sql: sql)
            return ids.compactMap { UUID(uuidString: $0) }
        }
    }

    /// Check if an identity is referenced by any host
    /// - Parameter identity: The identity to check
    /// - Returns: true if referenced, false otherwise
    func isReferenced(_ identity: Identity) throws -> Bool {
        let referenced = try findReferencedIdentities()
        return referenced.contains(identity.id)
    }
}
