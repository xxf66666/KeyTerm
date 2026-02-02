//
//  SyncEngine.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import CloudKit
import Foundation
import GRDB

/// Main sync coordinator for iCloud sync
@Observable
@MainActor
final class SyncEngine {
    static let shared = SyncEngine()

    private(set) var status: SyncStatus = .disabled
    private(set) var lastSyncDate: Date?
    private(set) var pendingChangeCount: Int = 0
    var lastError: String?

    private let cloudKit = CloudKitManager()
    private let converter: RecordConverter
    private let conflictResolver = ConflictResolver()
    private let database = AppDatabase.shared
    private var pushDebounceTask: Task<Void, Never>?

    private init() {
        self.converter = RecordConverter(zoneID: cloudKit.zoneID)
        self.lastSyncDate = UserDefaults.standard.object(forKey: Constants.Auth.lastSyncDateKey) as? Date
    }

    // MARK: - Enable / Disable

    func enable() async {
        status = .idle
        lastError = nil

        do {
            try await cloudKit.createZoneIfNeeded()
        } catch {
            let message = Self.friendlyErrorMessage(error)
            lastError = message
            status = .error
            print("[KeyTerm Sync] Failed to create zone: \(error)")
            return
        }

        // Subscription failure is non-fatal (push notifications are optional)
        do {
            try await cloudKit.createSubscriptionIfNeeded()
        } catch {
            print("[KeyTerm Sync] Failed to create subscription (non-fatal): \(error)")
        }

        await fullSync()
    }

    func disable() async {
        pushDebounceTask?.cancel()
        pushDebounceTask = nil
        status = .disabled
        cloudKit.saveChangeToken(nil)
        lastSyncDate = nil
        UserDefaults.standard.removeObject(forKey: Constants.Auth.lastSyncDateKey)
    }

    // MARK: - Full Sync

    func fullSync() async {
        guard status != .disabled else { return }
        status = .syncing
        lastError = nil

        do {
            try await pullRemoteChanges()
            try await pushLocalChanges()
            updateLastSyncDate()
            updatePendingCount()
            status = .idle
        } catch {
            handleSyncError(error)
        }
    }

    // MARK: - Pull Remote Changes

    func pullRemoteChanges() async throws {
        let token = cloudKit.loadChangeToken()
        let (changed, deleted, newToken) = try await cloudKit.fetchChanges(since: token)

        // Apply changes
        for record in changed {
            try applyRemoteChange(record)
        }

        // Apply deletes
        for (recordID, _) in deleted {
            try applyRemoteDelete(recordID)
        }

        // Save new token
        if let newToken = newToken {
            cloudKit.saveChangeToken(newToken)
        }
    }

    // MARK: - Push Local Changes

    func pushLocalChanges() async throws {
        let changes = try database.getUnsyncedChanges()
        guard !changes.isEmpty else { return }

        var processedIds: [Int64] = []

        // Deduplicate: keep only the latest change per recordId
        // Changes are ordered by id ASC, so later entries overwrite earlier ones
        var latestChange: [String: (recordType: String, recordId: String, changeType: String)] = [:]
        for change in changes {
            latestChange[change.recordId] = (change.recordType, change.recordId, change.changeType)
            processedIds.append(change.id)
        }

        var recordsToSave: [CKRecord] = []
        var recordIDsToDelete: [CKRecord.ID] = []

        for (_, change) in latestChange {
            switch change.changeType {
            case "insert", "update":
                if let record = try buildCKRecord(recordType: change.recordType, recordId: change.recordId) {
                    recordsToSave.append(record)
                }
            case "delete":
                let recordID = CKRecord.ID(recordName: change.recordId, zoneID: cloudKit.zoneID)
                recordIDsToDelete.append(recordID)
            default:
                break
            }
        }

        // Push saves
        if !recordsToSave.isEmpty {
            let savedRecords = try await pushWithRetry(records: recordsToSave)
            for record in savedRecords {
                try updateSystemFields(record)
            }
        }

        // Push deletes
        if !recordIDsToDelete.isEmpty {
            try await cloudKit.deleteRecords(recordIDsToDelete)
        }

        // Mark all processed changes as synced
        try database.markChangesSynced(ids: processedIds)
    }

    // MARK: - Debounced Push

    /// Schedule a push after a delay (called when local data changes)
    func schedulePush() {
        guard status != .disabled else { return }
        pushDebounceTask?.cancel()
        pushDebounceTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            do {
                try await pushLocalChanges()
                updateLastSyncDate()
                updatePendingCount()
            } catch {
                handleSyncError(error)
            }
        }
    }

    // MARK: - Trigger Sync (from push notification)

    func handleRemoteNotification() async {
        guard status != .disabled else { return }
        do {
            try await pullRemoteChanges()
            updateLastSyncDate()
        } catch {
            handleSyncError(error)
        }
    }

    // MARK: - Pull All from Cloud (full download)

    /// Fetch all records from CloudKit and write to local database
    func pullAllFromCloud() async throws {
        status = .syncing
        lastError = nil

        do {
            // Use fetchChanges with nil token to get ALL records (no queryable indexes needed)
            let (changed, _, newToken) = try await cloudKit.fetchChanges(since: nil)
            print("[KeyTerm Sync] Fetched \(changed.count) records from cloud")

            for record in changed {
                try applyRemoteChange(record)
            }

            if let newToken {
                cloudKit.saveChangeToken(newToken)
            }

            // Clear pending changes so we don't push back what we just pulled
            try database.write { db in
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }

            updateLastSyncDate()
            updatePendingCount()
            status = .idle
        } catch {
            status = .error
            lastError = String(localized: "Failed to download cloud data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to pull all from cloud: \(error)")
            throw error
        }
    }

    // MARK: - Clear Local Data

    /// Delete all local data (except device-specific Identity)
    func clearLocalData() async throws {
        status = .syncing
        lastError = nil

        do {
            try database.write { db in
                try db.execute(sql: "DELETE FROM host")
                try db.execute(sql: "DELETE FROM hostGroup")
                try db.execute(sql: "DELETE FROM hostTag")
                // Identity is device-specific, preserved
                try db.execute(sql: "DELETE FROM snippet")
                try db.execute(sql: "DELETE FROM sessionRecording")
                try db.execute(sql: "DELETE FROM sftpTransfer")
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }
            cloudKit.saveChangeToken(nil)
            updatePendingCount()
            status = .idle
            print("[KeyTerm Sync] Local data cleared")
        } catch {
            status = .error
            lastError = String(localized: "Failed to clear local data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to clear local data: \(error)")
            throw error
        }
    }

    // MARK: - Clear Cloud Data

    /// Delete all data from CloudKit by removing the zone
    func clearCloudData() async throws {
        let previousStatus = status
        status = .syncing
        lastError = nil

        do {
            try await cloudKit.deleteZone()
            // Recreate the zone for future syncs
            try await cloudKit.createZoneIfNeeded()
            cloudKit.saveChangeToken(nil)

            // Reset local sync metadata so records can be re-pushed
            // Identity is device-specific, not included in sync
            try database.write { db in
                let tables = ["host", "hostGroup", "hostTag", "snippet"]
                for table in tables {
                    try db.execute(sql: "UPDATE \(table) SET ckRecordSystemFields = NULL, syncStatus = 'pending'")
                }
                try db.execute(sql: "DELETE FROM syncChangeLog")
            }

            updatePendingCount()
            status = previousStatus
            print("[KeyTerm Sync] Cloud data cleared")
        } catch {
            status = .error
            lastError = String(localized: "Failed to clear cloud data: \(error.localizedDescription)")
            print("[KeyTerm Sync] Failed to clear cloud data: \(error)")
            throw error
        }
    }

    // MARK: - Private: Apply Remote Changes

    private func applyRemoteChange(_ record: CKRecord) throws {
        let systemFieldsData = converter.archiveSystemFields(of: record)

        switch record.recordType {
        case "KTHost":
            let host = converter.toHost(from: record)
            try database.write { db in
                var hostRecord = HostRecord(from: host)
                hostRecord.ckRecordSystemFields = systemFieldsData
                hostRecord.syncStatus = "synced"
                hostRecord.localModifiedAt = record.modificationDate
                hostRecord.isDeleted = false
                try hostRecord.save(db)
            }

        case "KTHostGroup":
            let group = converter.toHostGroup(from: record)
            try database.write { db in
                var groupRecord = HostGroupRecord(from: group)
                groupRecord.ckRecordSystemFields = systemFieldsData
                groupRecord.syncStatus = "synced"
                groupRecord.localModifiedAt = record.modificationDate
                groupRecord.isDeleted = false
                try groupRecord.save(db)
            }

        case "KTHostTag":
            let tag = converter.toHostTag(from: record)
            try database.write { db in
                var tagRecord = HostTagRecord(from: tag)
                tagRecord.ckRecordSystemFields = systemFieldsData
                tagRecord.syncStatus = "synced"
                tagRecord.localModifiedAt = record.modificationDate
                tagRecord.isDeleted = false
                try tagRecord.save(db)
            }

        case "KTIdentity":
            // Identity is device-specific (security-scoped bookmarks), skip sync
            break

        case "KTSnippet":
            let snippet = converter.toSnippet(from: record)
            try database.write { db in
                var snippetRecord = SnippetRecord(from: snippet)
                snippetRecord.ckRecordSystemFields = systemFieldsData
                snippetRecord.syncStatus = "synced"
                snippetRecord.localModifiedAt = record.modificationDate
                snippetRecord.isDeleted = false
                try snippetRecord.save(db)
            }

        default:
            break
        }
    }

    private func applyRemoteDelete(_ recordID: CKRecord.ID) throws {
        let id = recordID.recordName

        // Try deleting from all synced tables (only one will match)
        // Identity is not synced (device-specific)
        try database.write { db in
            _ = try HostRecord.filter(Column("id") == id).deleteAll(db)
            _ = try HostGroupRecord.filter(Column("id") == id).deleteAll(db)
            _ = try HostTagRecord.filter(Column("id") == id).deleteAll(db)
            _ = try SnippetRecord.filter(Column("id") == id).deleteAll(db)
        }
    }

    // MARK: - Private: Build CKRecord from Local Data

    private func buildCKRecord(recordType: String, recordId: String) throws -> CKRecord? {
        guard UUID(uuidString: recordId) != nil else { return nil }

        switch recordType {
        case "KTHost":
            return try database.read { db in
                guard let record = try HostRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toHost(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTHostGroup":
            return try database.read { db in
                guard let record = try HostGroupRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toGroup(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTHostTag":
            return try database.read { db in
                guard let record = try HostTagRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toTag(), existingSystemFields: record.ckRecordSystemFields)
            }

        case "KTIdentity":
            // Identity is device-specific, not synced
            return nil

        case "KTSnippet":
            return try database.read { db in
                guard let record = try SnippetRecord.filter(Column("id") == recordId).fetchOne(db) else { return nil }
                return self.converter.toCKRecord(record.toSnippet(), existingSystemFields: record.ckRecordSystemFields)
            }

        default:
            return nil
        }
    }

    // MARK: - Private: Push with Retry (Conflict Resolution)

    private func pushWithRetry(records: [CKRecord], retryCount: Int = 0) async throws -> [CKRecord] {
        do {
            return try await cloudKit.saveRecords(records)
        } catch let error as CKError {
            switch error.code {
            case .serverRecordChanged:
                // Conflict: resolve and retry
                guard retryCount < 3 else { throw error }
                var resolvedRecords: [CKRecord] = []
                for record in records {
                    if let serverRecord = error.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord {
                        let resolved = conflictResolver.resolve(local: record, server: serverRecord)
                        resolvedRecords.append(resolved)
                    } else {
                        resolvedRecords.append(record)
                    }
                }
                return try await pushWithRetry(records: resolvedRecords, retryCount: retryCount + 1)

            case .limitExceeded:
                // Batch too large: split and retry
                guard records.count > 1 else { throw error }
                let mid = records.count / 2
                let first = try await pushWithRetry(records: Array(records[..<mid]), retryCount: retryCount)
                let second = try await pushWithRetry(records: Array(records[mid...]), retryCount: retryCount)
                return first + second

            case .changeTokenExpired:
                // Token expired: reset and do full sync
                cloudKit.saveChangeToken(nil)
                throw error

            default:
                throw error
            }
        }
    }

    // MARK: - Private: Update System Fields

    private func updateSystemFields(_ record: CKRecord) throws {
        let systemFieldsData = converter.archiveSystemFields(of: record)
        let id = record.recordID.recordName

        try database.write { db in
            let tableName: String
            switch record.recordType {
            case "KTHost": tableName = "host"
            case "KTHostGroup": tableName = "hostGroup"
            case "KTHostTag": tableName = "hostTag"
            case "KTIdentity": tableName = "identity"
            case "KTSnippet": tableName = "snippet"
            default: return
            }

            try db.execute(
                sql: "UPDATE \(tableName) SET ckRecordSystemFields = ?, syncStatus = 'synced' WHERE id = ?",
                arguments: [systemFieldsData, id]
            )
        }
    }

    // MARK: - Private: Helpers

    private func updateLastSyncDate() {
        lastSyncDate = Date()
        UserDefaults.standard.set(lastSyncDate, forKey: Constants.Auth.lastSyncDateKey)
    }

    private func updatePendingCount() {
        pendingChangeCount = (try? database.getUnsyncedChanges().count) ?? 0
    }

    private func handleSyncError(_ error: Error) {
        lastError = Self.friendlyErrorMessage(error)
        if let ckError = error as? CKError {
            switch ckError.code {
            case .networkUnavailable, .networkFailure:
                status = .idle
            default:
                status = .error
            }
        } else {
            status = .error
        }
        print("[KeyTerm Sync] Error: \(error)")
    }

    private static func friendlyErrorMessage(_ error: Error) -> String {
        guard let ckError = error as? CKError else {
            return error.localizedDescription
        }
        switch ckError.code {
        case .networkUnavailable, .networkFailure:
            return String(localized: "Network unavailable, will retry automatically")
        case .serverRejectedRequest:
            return String(localized: "iCloud container not ready. Please verify iCloud (CloudKit) is configured in Xcode Signing & Capabilities.")
        case .notAuthenticated:
            return String(localized: "Please sign in to iCloud in System Settings")
        case .quotaExceeded:
            return String(localized: "iCloud storage is full")
        case .changeTokenExpired:
            return String(localized: "Sync token expired, re-syncing…")
        default:
            return ckError.localizedDescription
        }
    }
}
