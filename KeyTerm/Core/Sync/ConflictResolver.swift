//
//  ConflictResolver.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import CloudKit
import Foundation

struct ConflictResolver: Sendable {

    /// Resolve a conflict between local and server records using last-writer-wins.
    /// Returns the winning CKRecord to save.
    func resolve(local: CKRecord, server: CKRecord) -> CKRecord {
        let localDate = local["updatedAt"] as? Date ?? local.modificationDate ?? .distantPast
        let serverDate = server["updatedAt"] as? Date ?? server.modificationDate ?? .distantPast

        if localDate >= serverDate {
            // Local wins: copy local fields onto the server record (which has the latest change tag)
            for key in local.allKeys() {
                server[key] = local[key]
            }
            return server
        } else {
            // Server wins: keep the server record as-is
            return server
        }
    }
}
