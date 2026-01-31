//
//  SFTPTransfer.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Transfer direction
enum SFTPDirection: String, Codable, Sendable {
    case upload
    case download
}

/// Transfer status
enum SFTPTransferStatus: String, Codable, Sendable {
    case queued
    case inProgress
    case completed
    case failed
    case cancelled
}

/// Persistent record of a file transfer
struct SFTPTransfer: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var hostId: UUID?
    var hostAlias: String
    var direction: SFTPDirection
    var localPath: String
    var remotePath: String
    var fileName: String
    var fileSize: Int64
    var bytesTransferred: Int64
    var status: SFTPTransferStatus
    var errorMessage: String?
    var createdAt: Date
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        hostId: UUID? = nil,
        hostAlias: String,
        direction: SFTPDirection,
        localPath: String,
        remotePath: String,
        fileName: String,
        fileSize: Int64 = 0,
        bytesTransferred: Int64 = 0,
        status: SFTPTransferStatus = .queued,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.hostId = hostId
        self.hostAlias = hostAlias
        self.direction = direction
        self.localPath = localPath
        self.remotePath = remotePath
        self.fileName = fileName
        self.fileSize = fileSize
        self.bytesTransferred = bytesTransferred
        self.status = status
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}

// MARK: - Display
extension SFTPTransfer {
    var progress: Double {
        guard fileSize > 0 else { return 0 }
        return Double(bytesTransferred) / Double(fileSize)
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var formattedBytesTransferred: String {
        ByteCountFormatter.string(fromByteCount: bytesTransferred, countStyle: .file)
    }

    var directionIcon: String {
        direction == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill"
    }

    var directionColor: String {
        direction == .upload ? "blue" : "green"
    }
}
