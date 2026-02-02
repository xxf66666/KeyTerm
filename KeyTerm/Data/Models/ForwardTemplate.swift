//
//  ForwardTemplate.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 端口转发模板模型 (ForwardTemplate Model)
// 定义 SSH 端口转发规则，支持本地转发 (-L) 和动态 SOCKS 代理 (-D)。
// 每个模板可关联特定主机，也可作为通用模板独立使用。
// 对应数据库表:（当前为领域模型，待 M5 里程碑实现持久化）
// ============================================================================

import Foundation

/// SSH 端口转发模板模型
///
/// 描述一条 SSH 端口转发规则的完整配置，支持本地端口转发（-L）
/// 和动态 SOCKS 代理（-D）两种模式。可生成对应的 SSH 命令参数。
///
/// - SeeAlso: `SSHCommandBuilder`（构建 SSH 命令时使用转发参数）
struct ForwardTemplate: Codable, Identifiable, Hashable, Sendable {
    /// 转发规则唯一标识符
    var id: UUID
    /// 规则名称，方便用户识别（如 "MySQL 本地转发"）
    var name: String
    /// 转发类型（本地转发 / 动态 SOCKS）
    var type: ForwardType
    /// 本地绑定地址，nil 时默认为 127.0.0.1
    var bindAddr: String?
    /// 本地监听端口
    var localPort: Int
    /// 远程目标主机地址，仅本地转发 (-L) 使用
    var remoteHost: String?
    /// 远程目标端口，仅本地转发 (-L) 使用
    var remotePort: Int?
    /// 关联的主机 ID，nil 表示通用模板；关联 `Host.id`
    var hostId: UUID?
    /// 记录创建时间
    var createdAt: Date
    /// 最后更新时间
    var updatedAt: Date
    /// 最后启动转发的时间
    var lastStartedAt: Date?

    /// 端口转发类型枚举
    enum ForwardType: String, Codable, Sendable {
        /// 本地端口转发，对应 ssh -L 参数
        case local      // -L
        /// 动态 SOCKS 代理，对应 ssh -D 参数
        case dynamic    // -D
    }

    /// 初始化端口转发模板实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter name: 规则名称
    /// - Parameter type: 转发类型
    /// - Parameter bindAddr: 绑定地址，默认 nil（使用 127.0.0.1）
    /// - Parameter localPort: 本地端口
    /// - Parameter remoteHost: 远程主机，默认 nil（动态代理不需要）
    /// - Parameter remotePort: 远程端口，默认 nil（动态代理不需要）
    /// - Parameter hostId: 关联主机 ID，默认 nil
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter updatedAt: 更新时间，默认当前时间
    /// - Parameter lastStartedAt: 最后启动时间，默认 nil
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

// MARK: - SSH 参数生成
extension ForwardTemplate {
    /// 生成 SSH 端口转发命令参数
    ///
    /// 根据转发类型生成对应的 SSH 命令行参数：
    /// - 本地转发: `-L 绑定地址:本地端口:远程主机:远程端口`
    /// - 动态代理: `-D 绑定地址:本地端口`
    ///
    /// - Returns: SSH 转发参数字符串，配置不完整时返回空字符串
    var sshArgument: String {
        let bind = bindAddr ?? "127.0.0.1"
        switch type {
        case .local:
            // 本地转发需要远程主机和端口，缺失则返回空
            guard let remoteHost = remoteHost, let remotePort = remotePort else {
                return ""
            }
            return "-L \(bind):\(localPort):\(remoteHost):\(remotePort)"
        case .dynamic:
            // 动态 SOCKS 代理只需本地端口
            return "-D \(bind):\(localPort)"
        }
    }

    /// 人类可读的转发规则描述
    ///
    /// - 本地转发: "Local: 3306 → mysql.internal:3306"
    /// - 动态代理: "Dynamic SOCKS: 1080"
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
