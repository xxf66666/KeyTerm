//
//  CloudKitManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import CloudKit
import Foundation

/// Low-level CloudKit operations wrapper
final class CloudKitManager: Sendable {
    let container: CKContainer
    let privateDatabase: CKDatabase
    let zoneID: CKRecordZone.ID

    init() {
        self.container = CKContainer(identifier: Constants.CloudKit.containerIdentifier)
        self.privateDatabase = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(
            zoneName: Constants.CloudKit.zoneName,
            ownerName: CKCurrentUserDefaultName
        )
    }

    // MARK: - Zone Management

    /// Create the custom zone if it doesn't exist
    func createZoneIfNeeded() async throws {
        let zone = CKRecordZone(zoneID: zoneID)
        let _ = try await privateDatabase.modifyRecordZones(saving: [zone], deleting: [])
    }

    // MARK: - Subscription

    /// Create a subscription for zone changes
    func createSubscriptionIfNeeded() async throws {
        let subscriptionID = Constants.CloudKit.subscriptionID

        // Check if subscription exists
        do {
            let _ = try await privateDatabase.subscription(for: subscriptionID)
            return // Already exists
        } catch {
            // Subscription doesn't exist, create it
        }

        let subscription = CKRecordZoneSubscription(
            zoneID: zoneID,
            subscriptionID: subscriptionID
        )
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo

        let _ = try await privateDatabase.modifySubscriptions(saving: [subscription], deleting: [])
    }

    // MARK: - Record Operations

    /// Save records to CloudKit
    func saveRecords(_ records: [CKRecord]) async throws -> [CKRecord] {
        guard !records.isEmpty else { return [] }

        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: nil)
        operation.savePolicy = .changedKeys
        operation.isAtomic = true

        return try await withCheckedThrowingContinuation { continuation in
            var saved: [CKRecord] = []
            var operationError: Error?

            operation.perRecordSaveBlock = { _, result in
                switch result {
                case .success(let record):
                    saved.append(record)
                case .failure(let error):
                    operationError = error
                }
            }

            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    if let error = operationError {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: saved)
                    }
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    /// Delete records from CloudKit
    func deleteRecords(_ recordIDs: [CKRecord.ID]) async throws {
        guard !recordIDs.isEmpty else { return }

        let operation = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: recordIDs)
        operation.isAtomic = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume()
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    /// Fetch all records in the zone
    func fetchAllRecords() async throws -> [CKRecord] {
        var allRecords: [CKRecord] = []
        let recordTypes = ["KTHost", "KTHostGroup", "KTHostTag", "KTIdentity", "KTSnippet"]

        for recordType in recordTypes {
            do {
                let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
                let records = try await fetchRecords(query: query)
                allRecords.append(contentsOf: records)
            } catch let error as CKError where error.code == .unknownItem {
                // Record type doesn't exist in schema yet, skip
                print("[KeyTerm CloudKit] Record type '\(recordType)' not found in schema, skipping")
                continue
            }
        }

        return allRecords
    }

    /// Fetch records with a query
    private func fetchRecords(query: CKQuery) async throws -> [CKRecord] {
        var allRecords: [CKRecord] = []
        var cursor: CKQueryOperation.Cursor?

        let (results, nextCursor) = try await privateDatabase.records(
            matching: query,
            inZoneWith: zoneID,
            resultsLimit: CKQueryOperation.maximumResults
        )

        for (_, result) in results {
            if case .success(let record) = result {
                allRecords.append(record)
            }
        }
        cursor = nextCursor

        while let currentCursor = cursor {
            let (moreResults, moreCursor) = try await privateDatabase.records(
                continuingMatchFrom: currentCursor,
                resultsLimit: CKQueryOperation.maximumResults
            )
            for (_, result) in moreResults {
                if case .success(let record) = result {
                    allRecords.append(record)
                }
            }
            cursor = moreCursor
        }

        return allRecords
    }

    // MARK: - Zone Deletion

    /// Delete the custom zone and all its records
    func deleteZone() async throws {
        let _ = try await privateDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
    }

    // MARK: - Change Fetching

    /// Fetch zone changes since the given token
    func fetchChanges(since token: CKServerChangeToken?) async throws -> (
        changed: [CKRecord],
        deleted: [(CKRecord.ID, CKRecord.RecordType)],
        newToken: CKServerChangeToken?
    ) {
        try await withCheckedThrowingContinuation { continuation in
            var changedRecords: [CKRecord] = []
            var deletedRecordIDs: [(CKRecord.ID, CKRecord.RecordType)] = []
            var newToken: CKServerChangeToken?

            let config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
            config.previousServerChangeToken = token

            let operation = CKFetchRecordZoneChangesOperation(
                recordZoneIDs: [zoneID],
                configurationsByRecordZoneID: [zoneID: config]
            )

            operation.recordWasChangedBlock = { _, result in
                if case .success(let record) = result {
                    changedRecords.append(record)
                }
            }

            operation.recordWithIDWasDeletedBlock = { recordID, recordType in
                deletedRecordIDs.append((recordID, recordType))
            }

            operation.recordZoneChangeTokensUpdatedBlock = { _, serverToken, _ in
                newToken = serverToken
            }

            operation.recordZoneFetchResultBlock = { _, result in
                switch result {
                case .success(let (serverChangeToken, _, _)):
                    newToken = serverChangeToken
                case .failure:
                    break
                }
            }

            operation.fetchRecordZoneChangesResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: (changedRecords, deletedRecordIDs, newToken))
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    // MARK: - Token Persistence

    /// Save change token to UserDefaults
    func saveChangeToken(_ token: CKServerChangeToken?) {
        guard let token = token else {
            UserDefaults.standard.removeObject(forKey: Constants.Auth.serverChangeTokenKey)
            return
        }
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: Constants.Auth.serverChangeTokenKey)
        }
    }

    /// Load change token from UserDefaults
    func loadChangeToken() -> CKServerChangeToken? {
        guard let data = UserDefaults.standard.data(forKey: Constants.Auth.serverChangeTokenKey) else {
            return nil
        }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }
}
