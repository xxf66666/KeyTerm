//
//  HostTag.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import Foundation

/// Predefined tag that can be assigned to hosts
struct HostTag: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var colorHex: String?
    var order: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String? = nil,
        order: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.order = order
        self.createdAt = createdAt
    }

    /// Default tags to initialize
    static let defaults: [HostTag] = [
        HostTag(name: "Production", colorHex: "#EF4444", order: 0),
        HostTag(name: "Development", colorHex: "#22C55E", order: 1),
        HostTag(name: "Testing", colorHex: "#F59E0B", order: 2)
    ]
}
