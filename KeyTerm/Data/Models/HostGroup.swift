//
//  HostGroup.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

struct HostGroup: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var icon: String?
    var order: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        icon: String? = nil,
        order: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.order = order
        self.createdAt = createdAt
    }
}
