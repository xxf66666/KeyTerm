//
//  SFTPTransfer.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// SFTP 文件传输模型 (SFTPTransfer Model)
// 记录一次 SFTP 文件传输的完整状态，包括传输方向、路径、进度和状态。
// 支持上传和下载两个方向，以及排队、进行中、完成、失败、取消五种状态。
// 对应数据库表: sftpTransfer（通过 SFTPTransferRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// SFTP 传输方向枚举
enum SFTPDirection: String, Codable, Sendable {
    /// 上传：从本地到远程
    case upload
    /// 下载：从远程到本地
    case download
}

/// SFTP 传输状态枚举
enum SFTPTransferStatus: String, Codable, Sendable {
    /// 排队等待中
    case queued
    /// 传输进行中
    case inProgress
    /// 传输已完成
    case completed
    /// 传输失败
    case failed
    /// 传输已取消
    case cancelled
}

/// SFTP 文件传输记录模型
///
/// 持久化记录一次 SFTP 文件传输的完整信息，包括传输方向、本地/远程路径、
/// 文件大小、已传输字节数、传输状态和错误信息。支持传输进度跟踪和历史查询。
///
/// - SeeAlso: `SFTPTransferRecord`、`SFTPTransferRepository`
struct SFTPTransfer: Codable, Identifiable, Hashable, Sendable {
    /// 传输记录唯一标识符
    var id: UUID
    /// 关联主机 ID，主机被删除后可能为 nil
    var hostId: UUID?
    /// 传输时的主机别名（快照，不随主机修改而变化）
    var hostAlias: String
    /// 传输方向（上传 / 下载）
    var direction: SFTPDirection
    /// 本地文件路径
    var localPath: String
    /// 远程文件路径
    var remotePath: String
    /// 文件名（从路径中提取，方便 UI 展示）
    var fileName: String
    /// 文件总大小（字节）
    var fileSize: Int64
    /// 已传输字节数，用于计算进度
    var bytesTransferred: Int64
    /// 当前传输状态
    var status: SFTPTransferStatus
    /// 错误信息，仅在 status == .failed 时有值
    var errorMessage: String?
    /// 传输创建时间（加入队列的时间）
    var createdAt: Date
    /// 传输完成/失败/取消的时间
    var completedAt: Date?

    /// 初始化 SFTP 传输记录
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter hostId: 关联主机 ID，默认 nil
    /// - Parameter hostAlias: 主机别名
    /// - Parameter direction: 传输方向
    /// - Parameter localPath: 本地文件路径
    /// - Parameter remotePath: 远程文件路径
    /// - Parameter fileName: 文件名
    /// - Parameter fileSize: 文件大小，默认 0
    /// - Parameter bytesTransferred: 已传输字节数，默认 0
    /// - Parameter status: 传输状态，默认 .queued
    /// - Parameter errorMessage: 错误信息，默认 nil
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter completedAt: 完成时间，默认 nil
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

// MARK: - 显示相关
extension SFTPTransfer {
    /// 传输进度百分比（0.0 ~ 1.0），文件大小为 0 时返回 0
    var progress: Double {
        guard fileSize > 0 else { return 0 }
        return Double(bytesTransferred) / Double(fileSize)
    }

    /// 格式化的文件总大小（使用系统本地化格式，如 "1.2 MB"）
    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    /// 格式化的已传输大小（使用系统本地化格式）
    var formattedBytesTransferred: String {
        ByteCountFormatter.string(fromByteCount: bytesTransferred, countStyle: .file)
    }

    /// 传输方向对应的 SF Symbols 图标名称
    var directionIcon: String {
        direction == .upload ? "arrow.up.circle.fill" : "arrow.down.circle.fill"
    }

    /// 传输方向对应的颜色标识名称（上传蓝色、下载绿色）
    var directionColor: String {
        direction == .upload ? "blue" : "green"
    }
}
