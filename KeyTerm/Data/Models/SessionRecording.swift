//
//  SessionRecording.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// 会话录制模型 (SessionRecording Model)
// 记录一次 SSH 终端会话的录制元数据，包括关联主机、录制文件路径、
// 时长、终端尺寸等信息。录制文件以 .cast 格式存储（asciinema 兼容）。
// 对应数据库表: sessionRecording（通过 SessionRecordingRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// SSH 会话录制模型
///
/// 存储一次终端会话录制的元数据。实际录制内容以 .cast 文件（asciinema 格式）
/// 存储在 `~/Library/Application Support/KeyTerm/Recordings/` 目录下。
/// 支持手动录制和自动录制两种模式。
///
/// - SeeAlso: `SessionRecordingRecord`、`SessionRecordingRepository`
struct SessionRecording: Codable, Identifiable, Hashable, Sendable {
    /// 录制记录唯一标识符
    var id: UUID
    /// 关联主机 ID，主机被删除后可能为 nil
    var hostId: UUID?
    /// 录制时的主机别名（快照，不随主机修改而变化）
    var hostAlias: String
    /// 录制时的主机地址（快照）
    var hostname: String
    /// 录制标题，空时自动生成
    var title: String
    /// 录制文件的本地路径（.cast 格式）
    var filePath: String
    /// 录制文件大小（字节）
    var fileSize: Int64
    /// 录制时长（秒）
    var duration: TimeInterval
    /// 录制时终端列数
    var terminalCols: Int
    /// 录制时终端行数
    var terminalRows: Int
    /// 是否为自动录制（由设置中的自动录制选项触发）
    var isAutoRecorded: Bool
    /// 记录创建时间（即录制开始时间）
    var createdAt: Date
    /// 最后更新时间（录制结束或元数据修改时更新）
    var updatedAt: Date

    /// 初始化会话录制实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter hostId: 关联主机 ID，默认 nil
    /// - Parameter hostAlias: 主机别名
    /// - Parameter hostname: 主机地址
    /// - Parameter title: 录制标题，默认空字符串
    /// - Parameter filePath: 录制文件路径，默认空字符串
    /// - Parameter fileSize: 文件大小，默认 0
    /// - Parameter duration: 录制时长，默认 0
    /// - Parameter terminalCols: 终端列数，默认 80
    /// - Parameter terminalRows: 终端行数，默认 24
    /// - Parameter isAutoRecorded: 是否自动录制，默认 false
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter updatedAt: 更新时间，默认当前时间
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

// MARK: - 显示相关
extension SessionRecording {
    /// 显示标题：标题非空时直接使用，否则自动生成"主机别名 - 日期时间"格式
    var displayTitle: String {
        title.isEmpty ? "\(hostAlias) - \(createdAt.formatted(.dateTime.month().day().hour().minute()))" : title
    }

    /// 格式化的录制时长（如 "5m 30s" 或 "45s"）
    var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        if minutes > 0 {
            return "\(minutes)m \(seconds)s"
        }
        return "\(seconds)s"
    }

    /// 格式化的文件大小（使用系统本地化格式，如 "1.2 MB"）
    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}
