//
//  Snippet.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

struct Snippet: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var body: String
    var tags: [String]
    var folder: String?
    var order: Int
    var createdAt: Date
    var updatedAt: Date
    var lastUsedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        body: String,
        tags: [String] = [],
        folder: String? = nil,
        order: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.tags = tags
        self.folder = folder
        self.order = order
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - Variable Replacement
extension Snippet {
    func render(with host: Host?) -> String {
        var result = body

        let now = Date()
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"

        let replacements: [String: String] = [
            "{{date}}": dateFormatter.string(from: now),
            "{{time}}": timeFormatter.string(from: now),
            "{{host}}": host?.alias ?? "",
            "{{hostname}}": host?.hostname ?? "",
            "{{user}}": host?.user ?? "",
            "{{port}}": host.map { String($0.port) } ?? "22"
        ]

        for (placeholder, value) in replacements {
            result = result.replacingOccurrences(of: placeholder, with: value)
        }

        return result
    }
}
