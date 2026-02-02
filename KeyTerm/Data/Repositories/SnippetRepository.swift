//
//  SnippetRepository.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import Foundation
import GRDB

// MARK: - Database Record

/// Database record for Snippet (internal use only)
struct SnippetRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "snippet"

    var id: String
    var title: String
    var body: String
    var tags: String  // JSON encoded array
    var folder: String?
    var order: Int
    var createdAt: Date
    var updatedAt: Date
    var lastUsedAt: Date?

    // Sync metadata
    var ckRecordSystemFields: Data?
    var syncStatus: String?
    var localModifiedAt: Date?
    var isDeleted: Bool?

    // Convert from Snippet model
    init(from snippet: Snippet) {
        self.id = snippet.id.uuidString
        self.title = snippet.title
        self.body = snippet.body
        self.tags = (try? JSONEncoder().encode(snippet.tags)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        self.folder = snippet.folder
        self.order = snippet.order
        self.createdAt = snippet.createdAt
        self.updatedAt = snippet.updatedAt
        self.lastUsedAt = snippet.lastUsedAt
    }

    // Convert to Snippet model
    func toSnippet() -> Snippet {
        let tagsArray: [String] = {
            guard let data = tags.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return decoded
        }()

        return Snippet(
            id: UUID(uuidString: id) ?? UUID(),
            title: title,
            body: body,
            tags: tagsArray,
            folder: folder,
            order: order,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastUsedAt: lastUsedAt
        )
    }
}

// MARK: - Repository

/// Repository for Snippet data access
final class SnippetRepository: Sendable {
    static let shared = SnippetRepository()

    private let database: AppDatabase

    init(database: AppDatabase = .shared) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Get all snippets (excluding soft-deleted)
    func getAll() throws -> [Snippet] {
        try database.read { db in
            try SnippetRecord
                .filter(Column("isDeleted") == false || Column("isDeleted") == nil)
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// Get snippet by ID
    func get(id: UUID) throws -> Snippet? {
        try database.read { db in
            try SnippetRecord
                .filter(Column("id") == id.uuidString)
                .fetchOne(db)?
                .toSnippet()
        }
    }

    /// Save (insert or update) a snippet
    func save(_ snippet: Snippet) throws {
        var updatedSnippet = snippet
        updatedSnippet.updatedAt = Date()

        let isNew = try database.read { db in
            try SnippetRecord.filter(Column("id") == snippet.id.uuidString).fetchOne(db) == nil
        }

        try database.write { db in
            var record = SnippetRecord(from: updatedSnippet)
            record.localModifiedAt = Date()
            record.syncStatus = "pending"
            try record.save(db)
        }

        database.logSyncChange(
            recordType: "KTSnippet",
            recordId: snippet.id.uuidString,
            changeType: isNew ? "insert" : "update"
        )
    }

    /// Delete a snippet
    func delete(_ snippet: Snippet) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE snippet SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), snippet.id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTSnippet", recordId: snippet.id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try SnippetRecord
                    .filter(Column("id") == snippet.id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    /// Delete snippet by ID
    func delete(id: UUID) throws {
        if AuthState.shared.isLoggedIn {
            try database.write { db in
                try db.execute(
                    sql: "UPDATE snippet SET isDeleted = 1, syncStatus = 'pending', localModifiedAt = ? WHERE id = ?",
                    arguments: [Date(), id.uuidString]
                )
            }
            database.logSyncChange(recordType: "KTSnippet", recordId: id.uuidString, changeType: "delete")
        } else {
            try database.write { db in
                _ = try SnippetRecord
                    .filter(Column("id") == id.uuidString)
                    .deleteAll(db)
            }
        }
    }

    // MARK: - Queries

    /// Get snippets in a folder
    func getByFolder(_ folder: String?) throws -> [Snippet] {
        try database.read { db in
            let query: QueryInterfaceRequest<SnippetRecord>
            if let folder = folder {
                query = SnippetRecord.filter(Column("folder") == folder)
            } else {
                query = SnippetRecord.filter(Column("folder") == nil)
            }
            return try query
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// Get all unique folders
    func getAllFolders() throws -> [String] {
        try database.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT DISTINCT folder FROM snippet WHERE folder IS NOT NULL ORDER BY folder"
            )
        }
    }

    /// Get recently used snippets
    func getRecent(limit: Int = 10) throws -> [Snippet] {
        try database.read { db in
            try SnippetRecord
                .filter(Column("lastUsedAt") != nil)
                .order(Column("lastUsedAt").desc)
                .limit(limit)
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// Search snippets by keyword
    func search(keyword: String) throws -> [Snippet] {
        let pattern = "%\(keyword)%"
        return try database.read { db in
            try SnippetRecord
                .filter(
                    Column("title").like(pattern) ||
                    Column("body").like(pattern) ||
                    Column("tags").like(pattern) ||
                    Column("folder").like(pattern)
                )
                .order(Column("order"), Column("title").collating(.localizedCaseInsensitiveCompare))
                .fetchAll(db)
                .map { $0.toSnippet() }
        }
    }

    /// Update last used time
    func updateLastUsed(_ snippet: Snippet) throws {
        try database.write { db in
            try db.execute(
                sql: "UPDATE snippet SET lastUsedAt = ?, updatedAt = ? WHERE id = ?",
                arguments: [Date(), Date(), snippet.id.uuidString]
            )
        }
    }

    /// Get next order number for a folder
    func getNextOrder(folder: String?) throws -> Int {
        try database.read { db in
            let query: String
            let arguments: StatementArguments

            if let folder = folder {
                query = "SELECT COALESCE(MAX(\"order\"), -1) + 1 FROM snippet WHERE folder = ?"
                arguments = [folder]
            } else {
                query = "SELECT COALESCE(MAX(\"order\"), -1) + 1 FROM snippet WHERE folder IS NULL"
                arguments = []
            }

            return try Int.fetchOne(db, sql: query, arguments: arguments) ?? 0
        }
    }

    /// Get snippet count
    func count() throws -> Int {
        try database.read { db in
            try SnippetRecord.fetchCount(db)
        }
    }
}
