//
//  Identity.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

struct Identity: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var type: IdentityType
    var keyPathBookmark: Data?
    var keyDisplayName: String?
    var keychainRef: String?
    var createdAt: Date
    var updatedAt: Date

    enum IdentityType: String, Codable, Sendable {
        case agent
        case keyfile
        case password
    }

    init(
        id: UUID = UUID(),
        type: IdentityType,
        keyPathBookmark: Data? = nil,
        keyDisplayName: String? = nil,
        keychainRef: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.keyPathBookmark = keyPathBookmark
        self.keyDisplayName = keyDisplayName
        self.keychainRef = keychainRef
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
