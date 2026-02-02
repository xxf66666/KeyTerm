//
//  ConnectionLog.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//
// ============================================================================
// 连接日志模块
//
// 本模块提供带时间戳的连接进度日志功能，用于在 SSH 连接过程中向用户
// 展示详细的连接步骤和状态信息。
//
// 日志条目生命周期：
//   1. start() — 开始记录，添加"初始化"条目
//   2. addEntry() — 添加新条目，自动将上一个 inProgress 条目标记为 completed
//   3. markConnected() / markFailed() — 结束记录，标记最终状态
//
// 每个条目包含：
//   - 阶段（Phase）：表示当前处于连接流程的哪个环节
//   - 消息：具体的描述文本
//   - 时间戳：记录时间
//   - 状态：inProgress / completed / failed
//
// 线程要求：
//   标记为 @MainActor，所有操作必须在主线程执行，
//   因为日志条目直接驱动 UI 更新。
// ============================================================================

import Foundation

// MARK: - 连接日志

/// 连接进度日志记录器
///
/// 跟踪 SSH 连接过程中的各个阶段，记录带时间戳的日志条目。
/// 日志条目可直接绑定到 SwiftUI 视图以展示连接进度。
///
/// **关联组件：**
/// - `SSHSession`：在连接各阶段调用本类的方法记录日志
/// - 连接进度视图：绑定 `entries` 数组展示实时进度
///
/// **线程要求：** 标记为 @MainActor，所有方法必须在主线程调用
@Observable
@MainActor
final class ConnectionLog {

    // MARK: - 日志条目

    /// 单条日志记录
    ///
    /// 包含阶段、消息、时间戳和当前状态。
    /// 遵循 Identifiable 以支持 SwiftUI 的 ForEach 列表渲染。
    struct Entry: Identifiable {
        /// 条目唯一标识符
        let id = UUID()
        /// 所属的连接阶段
        let phase: Phase
        /// 描述消息文本
        let message: String
        /// 记录时间戳
        let timestamp: Date
        /// 当前状态（进行中 / 已完成 / 已失败）
        var status: Status

        /// 日志条目的状态
        enum Status {
            /// 正在进行中（显示加载指示器）
            case inProgress
            /// 已完成（显示成功标记）
            case completed
            /// 已失败（显示错误标记）
            case failed
        }
    }

    // MARK: - 连接阶段

    /// SSH 连接的各个阶段
    ///
    /// 用于标识日志条目所属的连接环节，便于 UI 展示不同图标或颜色。
    enum Phase: String {
        /// 初始化阶段（创建 PTY、准备参数）
        case starting
        /// 网络连接阶段（TCP 握手、SSH 协商）
        case connecting
        /// 主机密钥验证阶段
        case hostKeyVerification
        /// 身份认证阶段（密码/密钥认证）
        case authenticating
        /// 连接已建立
        case connected
        /// 连接失败
        case failed
    }

    // MARK: - 属性

    /// 所有日志条目（按时间顺序排列）
    private(set) var entries: [Entry] = []

    /// 日志是否处于活跃状态（连接过程中为 true，连接成功/失败后为 false）
    private(set) var isActive = false

    // MARK: - 公开方法

    /// 开始记录连接日志
    ///
    /// 清空之前的日志条目，标记为活跃状态，
    /// 并添加一条"初始化 SSH 连接"的起始条目。
    func start() {
        entries = []
        isActive = true
        addEntry(phase: .starting, message: String(localized: "Initializing SSH connection..."))
    }

    /// 添加一条日志条目
    ///
    /// 自动将上一个处于 inProgress 状态的条目标记为 completed，
    /// 然后追加新条目。如果新条目的阶段是 connected 或 failed，
    /// 则直接标记为 completed（终态）。
    ///
    /// - Parameters:
    ///   - phase: 连接阶段
    ///   - message: 描述消息
    func addEntry(phase: Phase, message: String) {
        // 将前一个进行中的条目标记为已完成
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .completed
        }

        let entry = Entry(
            phase: phase,
            message: message,
            timestamp: Date(),
            // 终态阶段（connected / failed）直接标记为 completed
            status: phase == .connected || phase == .failed ? .completed : .inProgress
        )
        entries.append(entry)
    }

    /// 标记连接失败
    ///
    /// 将最后一个进行中的条目标记为 failed，
    /// 添加一条失败阶段的日志，并将日志标记为非活跃。
    ///
    /// - Parameter message: 失败原因描述
    func markFailed(message: String) {
        // 将最后一个进行中的条目标记为失败
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .failed
        }
        addEntry(phase: .failed, message: message)
        isActive = false
    }

    /// 标记连接成功
    ///
    /// 将最后一个进行中的条目标记为 completed，
    /// 添加一条"连接已建立"的日志，并将日志标记为非活跃。
    func markConnected() {
        // 将最后一个进行中的条目标记为已完成
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .completed
        }
        addEntry(phase: .connected, message: String(localized: "Connection established"))
        isActive = false
    }

    /// 重置日志（清空所有条目并标记为非活跃）
    func reset() {
        entries = []
        isActive = false
    }
}
