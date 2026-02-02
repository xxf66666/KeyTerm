//
//  RecordConverter.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import CloudKit
import Foundation
import GRDB

/// Converts between GRDB Records and CKRecords
struct RecordConverter: Sendable {

    private let zoneID: CKRecordZone.ID

    init(zoneID: CKRecordZone.ID) {
        self.zoneID = zoneID
    }

    // MARK: - Host

    func toCKRecord(_ host: Host, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHost", id: host.id.uuidString, systemFields: existingSystemFields)
        record["alias"] = host.alias
        record["hostname"] = host.hostname
        record["user"] = host.user
        record["port"] = host.port as NSNumber
        record["groupId"] = host.groupId?.uuidString
        record["tags"] = encodeJSON(host.tags)
        record["notes"] = host.notes
        record["isFavorite"] = host.isFavorite ? 1 : 0
        record["proxyJump"] = host.proxyJump
        record["identityId"] = host.identityId?.uuidString
        record["extraOptions"] = host.extraOptions
        record["iconName"] = host.iconName
        record["createdAt"] = host.createdAt
        record["updatedAt"] = host.updatedAt
        record["lastConnectedAt"] = host.lastConnectedAt
        record["lastStatus"] = host.lastStatus?.rawValue
        return record
    }

    func toHost(from record: CKRecord) -> Host {
        Host(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            alias: record["alias"] as? String ?? "",
            hostname: record["hostname"] as? String ?? "",
            user: record["user"] as? String,
            port: (record["port"] as? NSNumber)?.intValue ?? 22,
            groupId: (record["groupId"] as? String).flatMap { UUID(uuidString: $0) },
            tags: decodeJSON(record["tags"] as? String),
            notes: record["notes"] as? String,
            isFavorite: (record["isFavorite"] as? NSNumber)?.boolValue ?? false,
            proxyJump: record["proxyJump"] as? String,
            identityId: (record["identityId"] as? String).flatMap { UUID(uuidString: $0) },
            extraOptions: record["extraOptions"] as? String,
            iconName: record["iconName"] as? String,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date(),
            lastConnectedAt: record["lastConnectedAt"] as? Date,
            lastStatus: (record["lastStatus"] as? String).flatMap { Host.ConnectionStatus(rawValue: $0) }
        )
    }

    // MARK: - HostGroup

    func toCKRecord(_ group: HostGroup, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHostGroup", id: group.id.uuidString, systemFields: existingSystemFields)
        record["name"] = group.name
        record["icon"] = group.icon
        record["order"] = group.order as NSNumber
        record["createdAt"] = group.createdAt
        return record
    }

    func toHostGroup(from record: CKRecord) -> HostGroup {
        HostGroup(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            name: record["name"] as? String ?? "",
            icon: record["icon"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date()
        )
    }

    // MARK: - HostTag

    func toCKRecord(_ tag: HostTag, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHostTag", id: tag.id.uuidString, systemFields: existingSystemFields)
        record["name"] = tag.name
        record["colorHex"] = tag.colorHex
        record["order"] = tag.order as NSNumber
        record["createdAt"] = tag.createdAt
        return record
    }

    func toHostTag(from record: CKRecord) -> HostTag {
        HostTag(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            name: record["name"] as? String ?? "",
            colorHex: record["colorHex"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date()
        )
    }

    // MARK: - Identity

    func toCKRecord(_ identity: Identity, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTIdentity", id: identity.id.uuidString, systemFields: existingSystemFields)
        record["type"] = identity.type.rawValue
        // keyPathBookmark is device-specific, don't sync
        record["keyDisplayName"] = identity.keyDisplayName
        record["keychainRef"] = identity.keychainRef
        record["createdAt"] = identity.createdAt
        record["updatedAt"] = identity.updatedAt
        return record
    }

    func toIdentity(from record: CKRecord) -> Identity {
        Identity(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            type: Identity.IdentityType(rawValue: record["type"] as? String ?? "") ?? .password,
            keyPathBookmark: nil, // Device-specific, must be re-selected
            keyDisplayName: record["keyDisplayName"] as? String,
            keychainRef: record["keychainRef"] as? String,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date()
        )
    }

    // MARK: - Snippet

    func toCKRecord(_ snippet: Snippet, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTSnippet", id: snippet.id.uuidString, systemFields: existingSystemFields)
        record["title"] = snippet.title
        record["body"] = snippet.body
        record["tags"] = encodeJSON(snippet.tags)
        record["folder"] = snippet.folder
        record["order"] = snippet.order as NSNumber
        record["createdAt"] = snippet.createdAt
        record["updatedAt"] = snippet.updatedAt
        record["lastUsedAt"] = snippet.lastUsedAt
        return record
    }

    func toSnippet(from record: CKRecord) -> Snippet {
        Snippet(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            title: record["title"] as? String ?? "",
            body: record["body"] as? String ?? "",
            tags: decodeJSON(record["tags"] as? String),
            folder: record["folder"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date(),
            lastUsedAt: record["lastUsedAt"] as? Date
        )
    }

    // MARK: - System Fields

    /// Archive CKRecord system fields for later restoration
    func archiveSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    // MARK: - Private Helpers

    private func restoreOrCreate(type: String, id: String, systemFields: Data?) -> CKRecord {
        if let data = systemFields,
           let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) {
            unarchiver.requiresSecureCoding = true
            if let record = CKRecord(coder: unarchiver) {
                unarchiver.finishDecoding()
                return record
            }
            unarchiver.finishDecoding()
        }

        let recordID = CKRecord.ID(recordName: id, zoneID: zoneID)
        return CKRecord(recordType: type, recordID: recordID)
    }

    private func encodeJSON(_ array: [String]) -> String {
        (try? JSONEncoder().encode(array)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    private func decodeJSON(_ string: String?) -> [String] {
        guard let data = string?.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }
}
