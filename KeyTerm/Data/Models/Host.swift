//
//  Host.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

struct Host: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var alias: String
    var hostname: String
    var user: String?
    var port: Int
    var groupId: UUID?
    var tags: [String]
    var notes: String?
    var isFavorite: Bool
    var proxyJump: String?
    var identityId: UUID?
    var extraOptions: String?
    var iconName: String?
    var createdAt: Date
    var updatedAt: Date
    var lastConnectedAt: Date?
    var lastStatus: ConnectionStatus?

    enum ConnectionStatus: String, Codable, Sendable {
        case success
        case failed
    }

    init(
        id: UUID = UUID(),
        alias: String,
        hostname: String,
        user: String? = nil,
        port: Int = 22,
        groupId: UUID? = nil,
        tags: [String] = [],
        notes: String? = nil,
        isFavorite: Bool = false,
        proxyJump: String? = nil,
        identityId: UUID? = nil,
        extraOptions: String? = nil,
        iconName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastConnectedAt: Date? = nil,
        lastStatus: ConnectionStatus? = nil
    ) {
        self.id = id
        self.alias = alias
        self.hostname = hostname
        self.user = user
        self.port = port
        self.groupId = groupId
        self.tags = tags
        self.notes = notes
        self.isFavorite = isFavorite
        self.proxyJump = proxyJump
        self.identityId = identityId
        self.extraOptions = extraOptions
        self.iconName = iconName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastConnectedAt = lastConnectedAt
        self.lastStatus = lastStatus
    }
}

// MARK: - Display
extension Host {
    var displayName: String {
        alias.isEmpty ? hostname : alias
    }

    var connectionString: String {
        let userPart = user.map { "\($0)@" } ?? ""
        let portPart = port != 22 ? ":\(port)" : ""
        return "\(userPart)\(hostname)\(portPart)"
    }
}
