//
//  ForwardTemplate.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

struct ForwardTemplate: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var type: ForwardType
    var bindAddr: String?
    var localPort: Int
    var remoteHost: String?
    var remotePort: Int?
    var hostId: UUID?
    var createdAt: Date
    var updatedAt: Date
    var lastStartedAt: Date?

    enum ForwardType: String, Codable, Sendable {
        case local      // -L
        case dynamic    // -D
    }

    init(
        id: UUID = UUID(),
        name: String,
        type: ForwardType,
        bindAddr: String? = nil,
        localPort: Int,
        remoteHost: String? = nil,
        remotePort: Int? = nil,
        hostId: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastStartedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.bindAddr = bindAddr
        self.localPort = localPort
        self.remoteHost = remoteHost
        self.remotePort = remotePort
        self.hostId = hostId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastStartedAt = lastStartedAt
    }
}

// MARK: - SSH Argument
extension ForwardTemplate {
    /// Generate SSH forward argument
    var sshArgument: String {
        let bind = bindAddr ?? "127.0.0.1"
        switch type {
        case .local:
            guard let remoteHost = remoteHost, let remotePort = remotePort else {
                return ""
            }
            return "-L \(bind):\(localPort):\(remoteHost):\(remotePort)"
        case .dynamic:
            return "-D \(bind):\(localPort)"
        }
    }

    var displayString: String {
        switch type {
        case .local:
            let remote = remoteHost.map { "\($0):\(remotePort ?? 0)" } ?? "?"
            return "Local: \(localPort) → \(remote)"
        case .dynamic:
            return "Dynamic SOCKS: \(localPort)"
        }
    }
}
