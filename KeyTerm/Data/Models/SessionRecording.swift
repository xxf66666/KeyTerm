//
//  SessionRecording.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

struct SessionRecording: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var hostId: UUID?
    var hostAlias: String
    var hostname: String
    var title: String
    var filePath: String
    var fileSize: Int64
    var duration: TimeInterval
    var terminalCols: Int
    var terminalRows: Int
    var isAutoRecorded: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        hostId: UUID? = nil,
        hostAlias: String,
        hostname: String,
        title: String = "",
        filePath: String = "",
        fileSize: Int64 = 0,
        duration: TimeInterval = 0,
        terminalCols: Int = 80,
        terminalRows: Int = 24,
        isAutoRecorded: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.hostId = hostId
        self.hostAlias = hostAlias
        self.hostname = hostname
        self.title = title
        self.filePath = filePath
        self.fileSize = fileSize
        self.duration = duration
        self.terminalCols = terminalCols
        self.terminalRows = terminalRows
        self.isAutoRecorded = isAutoRecorded
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Display
extension SessionRecording {
    var displayTitle: String {
        title.isEmpty ? "\(hostAlias) - \(createdAt.formatted(.dateTime.month().day().hour().minute()))" : title
    }

    var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        if minutes > 0 {
            return "\(minutes)m \(seconds)s"
        }
        return "\(seconds)s"
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}
