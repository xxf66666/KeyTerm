//
//  AppDatabase.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation
import GRDB

/// The application database manager
final class AppDatabase: Sendable {
    /// The shared database instance
    static let shared: AppDatabase = {
        do {
            return try AppDatabase()
        } catch {
            fatalError("Failed to initialize database: \(error)")
        }
    }()

    /// The database connection
    private let dbQueue: DatabaseQueue

    /// Database path
    private static var databasePath: String {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let appFolder = appSupport.appendingPathComponent("KeyTerm", isDirectory: true)

        // Create directory if needed
        try? FileManager.default.createDirectory(
            at: appFolder,
            withIntermediateDirectories: true
        )

        return appFolder.appendingPathComponent("keyterm.sqlite").path
    }

    private init() throws {
        dbQueue = try DatabaseQueue(path: Self.databasePath)
        try migrator.migrate(dbQueue)

        // Initialize default tags if needed
        try? HostTagRepository(database: self).initializeDefaultsIfNeeded()
    }

    // MARK: - Migrations

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        #if DEBUG
        // Speed up development by nuking the database when migrations change
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("v1") { db in
            // Create hosts table
            try db.create(table: "host") { t in
                t.column("id", .text).primaryKey()
                t.column("alias", .text).notNull()
                t.column("hostname", .text).notNull()
                t.column("user", .text)
                t.column("port", .integer).notNull().defaults(to: 22)
                t.column("groupId", .text)
                t.column("tags", .text).notNull().defaults(to: "[]")
                t.column("notes", .text)
                t.column("isFavorite", .boolean).notNull().defaults(to: false)
                t.column("proxyJump", .text)
                t.column("identityId", .text)
                t.column("extraOptions", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("lastConnectedAt", .datetime)
                t.column("lastStatus", .text)
            }

            // Create host groups table
            try db.create(table: "hostGroup") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("icon", .text)
                t.column("order", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
            }

            // Create index for faster lookups
            try db.create(index: "host_hostname", on: "host", columns: ["hostname"])
            try db.create(index: "host_groupId", on: "host", columns: ["groupId"])
            try db.create(index: "host_isFavorite", on: "host", columns: ["isFavorite"])
        }

        // M3: Identity management
        migrator.registerMigration("v2_identity") { db in
            // Create identity table
            try db.create(table: "identity") { t in
                t.column("id", .text).primaryKey()
                t.column("type", .text).notNull()
                t.column("keyPathBookmark", .blob)
                t.column("keyDisplayName", .text)
                t.column("keychainRef", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            // Create indexes
            try db.create(index: "identity_type", on: "identity", columns: ["type"])
            try db.create(index: "identity_createdAt", on: "identity", columns: ["createdAt"])
        }

        // M4: Host icon
        migrator.registerMigration("v3_host_icon") { db in
            try db.alter(table: "host") { t in
                t.add(column: "iconName", .text)
            }
        }

        // M5: Host tags catalog
        migrator.registerMigration("v4_host_tags") { db in
            try db.create(table: "hostTag") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull().unique()
                t.column("colorHex", .text)
                t.column("order", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(index: "hostTag_order", on: "hostTag", columns: ["order"])
        }

        // M4: Command snippets
        migrator.registerMigration("v5_snippet") { db in
            try db.create(table: "snippet") { t in
                t.column("id", .text).primaryKey()
                t.column("title", .text).notNull()
                t.column("body", .text).notNull()
                t.column("tags", .text).notNull().defaults(to: "[]")
                t.column("folder", .text)
                t.column("order", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("lastUsedAt", .datetime)
            }

            try db.create(index: "snippet_folder", on: "snippet", columns: ["folder"])
            try db.create(index: "snippet_order", on: "snippet", columns: ["order"])
        }

        // M6: Session recordings
        migrator.registerMigration("v6_session_recording") { db in
            try db.create(table: "sessionRecording") { t in
                t.column("id", .text).primaryKey()
                t.column("hostId", .text)
                t.column("hostAlias", .text).notNull()
                t.column("hostname", .text).notNull()
                t.column("title", .text).notNull().defaults(to: "")
                t.column("filePath", .text).notNull()
                t.column("fileSize", .integer).notNull().defaults(to: 0)
                t.column("duration", .double).notNull().defaults(to: 0)
                t.column("terminalCols", .integer).notNull().defaults(to: 80)
                t.column("terminalRows", .integer).notNull().defaults(to: 24)
                t.column("isAutoRecorded", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            try db.create(index: "sessionRecording_hostId", on: "sessionRecording", columns: ["hostId"])
            try db.create(index: "sessionRecording_createdAt", on: "sessionRecording", columns: ["createdAt"])
        }

        // M7: SFTP transfer history
        migrator.registerMigration("v7_sftp_transfer") { db in
            try db.create(table: "sftpTransfer") { t in
                t.column("id", .text).primaryKey()
                t.column("hostId", .text)
                t.column("hostAlias", .text).notNull()
                t.column("direction", .text).notNull()
                t.column("localPath", .text).notNull()
                t.column("remotePath", .text).notNull()
                t.column("fileName", .text).notNull()
                t.column("fileSize", .integer).notNull().defaults(to: 0)
                t.column("bytesTransferred", .integer).notNull().defaults(to: 0)
                t.column("status", .text).notNull()
                t.column("errorMessage", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("completedAt", .datetime)
            }

            try db.create(index: "sftpTransfer_hostId", on: "sftpTransfer", columns: ["hostId"])
            try db.create(index: "sftpTransfer_status", on: "sftpTransfer", columns: ["status"])
            try db.create(index: "sftpTransfer_createdAt", on: "sftpTransfer", columns: ["createdAt"])
        }

        // Sync metadata for iCloud sync
        migrator.registerMigration("v8_sync_metadata") { db in
            // Add sync columns to syncable tables
            let syncableTables = ["host", "hostGroup", "hostTag", "identity", "snippet"]
            for table in syncableTables {
                try db.alter(table: table) { t in
                    t.add(column: "ckRecordSystemFields", .blob)
                    t.add(column: "syncStatus", .text).defaults(to: "pending")
                    t.add(column: "localModifiedAt", .datetime)
                    t.add(column: "isDeleted", .boolean).defaults(to: false)
                }
            }

            // Create sync change log table
            try db.create(table: "syncChangeLog") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("recordType", .text).notNull()
                t.column("recordId", .text).notNull()
                t.column("changeType", .text).notNull()
                t.column("timestamp", .datetime).notNull()
                t.column("isSynced", .boolean).notNull().defaults(to: false)
            }

            try db.create(index: "syncChangeLog_isSynced", on: "syncChangeLog", columns: ["isSynced"])
        }

        return migrator
    }

    // MARK: - Sync Change Log

    /// Log a sync change (only when user is logged in)
    func logSyncChange(recordType: String, recordId: String, changeType: String) {
        guard AuthState.shared.isLoggedIn else { return }
        try? write { db in
            try db.execute(
                sql: """
                    INSERT INTO syncChangeLog (recordType, recordId, changeType, timestamp, isSynced)
                    VALUES (?, ?, ?, ?, 0)
                    """,
                arguments: [recordType, recordId, changeType, Date()]
            )
        }
    }

    /// Get unsynced changes
    func getUnsyncedChanges() throws -> [(id: Int64, recordType: String, recordId: String, changeType: String)] {
        try read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, recordType, recordId, changeType
                FROM syncChangeLog
                WHERE isSynced = 0
                ORDER BY id ASC
                """)
            return rows.map {
                (id: $0["id"], recordType: $0["recordType"], recordId: $0["recordId"], changeType: $0["changeType"])
            }
        }
    }

    /// Mark changes as synced
    func markChangesSynced(ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try write { db in
            let placeholders = ids.map { _ in "?" }.joined(separator: ",")
            try db.execute(
                sql: "UPDATE syncChangeLog SET isSynced = 1 WHERE id IN (\(placeholders))",
                arguments: StatementArguments(ids.map { DatabaseValue(value: $0) })
            )
        }
    }

    // MARK: - Database Access

    /// Execute a database read operation
    func read<T>(_ block: (Database) throws -> T) throws -> T {
        try dbQueue.read(block)
    }

    /// Execute a database write operation
    func write<T>(_ block: (Database) throws -> T) throws -> T {
        try dbQueue.write(block)
    }
}
