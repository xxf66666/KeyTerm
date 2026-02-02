//
//  Host.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 主机模型 (Host Model)
// 表示一个 SSH 远程主机的完整配置信息，是整个应用的核心领域模型。
// 包含连接参数（主机名、端口、用户名）、分组/标签/收藏等组织信息，
// 以及代理跳转、身份认证、额外选项等高级 SSH 配置。
// 对应数据库表: host（通过 HostRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// SSH 远程主机模型
///
/// 描述一个 SSH 连接目标的所有配置信息，包括基本连接参数、分组与标签、
/// 认证身份、代理跳转以及连接状态记录等。作为纯值类型，线程安全（Sendable）。
///
/// - Note: 敏感凭据（密码/密钥口令）不存储在此模型中，而是通过 `KeychainManager` 管理。
/// - SeeAlso: `HostRecord`（数据库记录层）、`HostRepository`（数据访问层）
struct Host: Codable, Identifiable, Hashable, Sendable {
    /// 主机唯一标识符，自动生成 UUID
    var id: UUID
    /// 主机别名，用于侧边栏显示（用户自定义的友好名称）
    var alias: String
    /// 主机地址（IP 或域名），用于 SSH 连接
    var hostname: String
    /// SSH 登录用户名，nil 时使用系统默认用户
    var user: String?
    /// SSH 端口号，默认 22
    var port: Int
    /// 所属分组 ID，nil 表示未分组；关联 `HostGroup.id`
    var groupId: UUID?
    /// 标签列表，用于多维度分类筛选（如 "Production"、"Development"）
    var tags: [String]
    /// 用户备注信息
    var notes: String?
    /// 是否收藏，收藏的主机会在侧边栏优先展示
    var isFavorite: Bool
    /// SSH ProxyJump 配置（跳板机），对应 ssh -J 参数
    var proxyJump: String?
    /// 关联的身份认证 ID，引用 `Identity.id`
    var identityId: UUID?
    /// 额外 SSH 选项，会追加到 ssh 命令参数中
    var extraOptions: String?
    /// 自定义图标名称（SF Symbols 名称）
    var iconName: String?
    /// 记录创建时间
    var createdAt: Date
    /// 最后更新时间
    var updatedAt: Date
    /// 最后一次成功/失败连接的时间
    var lastConnectedAt: Date?
    /// 最后一次连接的状态（成功/失败）
    var lastStatus: ConnectionStatus?

    /// 连接状态枚举，记录最近一次 SSH 连接的结果
    enum ConnectionStatus: String, Codable, Sendable {
        /// 连接成功
        case success
        /// 连接失败
        case failed
    }

    /// 初始化主机实例
    ///
    /// 提供所有属性的默认值，方便快速创建主机配置。
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter alias: 主机别名
    /// - Parameter hostname: 主机地址
    /// - Parameter user: SSH 用户名，默认 nil
    /// - Parameter port: SSH 端口，默认 22
    /// - Parameter groupId: 分组 ID，默认 nil（未分组）
    /// - Parameter tags: 标签数组，默认空
    /// - Parameter notes: 备注，默认 nil
    /// - Parameter isFavorite: 是否收藏，默认 false
    /// - Parameter proxyJump: 跳板机配置，默认 nil
    /// - Parameter identityId: 身份认证 ID，默认 nil
    /// - Parameter extraOptions: 额外 SSH 选项，默认 nil
    /// - Parameter iconName: 自定义图标，默认 nil
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter updatedAt: 更新时间，默认当前时间
    /// - Parameter lastConnectedAt: 最后连接时间，默认 nil
    /// - Parameter lastStatus: 最后连接状态，默认 nil
    init(
        id: UUID = UUID(),
        alias: String,
        hostname: String,
        user: String? = nil,
        port: Int = 22,
        groupId: UUID? = nil,
        tags: [String] = [],
        notes: String? = nil,
        isFavorite: Bool = false,
        proxyJump: String? = nil,
        identityId: UUID? = nil,
        extraOptions: String? = nil,
        iconName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastConnectedAt: Date? = nil,
        lastStatus: ConnectionStatus? = nil
    ) {
        self.id = id
        self.alias = alias
        self.hostname = hostname
        self.user = user
        self.port = port
        self.groupId = groupId
        self.tags = tags
        self.notes = notes
        self.isFavorite = isFavorite
        self.proxyJump = proxyJump
        self.identityId = identityId
        self.extraOptions = extraOptions
        self.iconName = iconName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastConnectedAt = lastConnectedAt
        self.lastStatus = lastStatus
    }
}

// MARK: - 显示相关
extension Host {
    /// 显示名称：优先使用别名，别名为空时使用主机地址
    var displayName: String {
        alias.isEmpty ? hostname : alias
    }

    /// SSH 连接字符串，格式为 user@hostname:port（省略默认端口 22）
    var connectionString: String {
        let userPart = user.map { "\($0)@" } ?? ""
        let portPart = port != 22 ? ":\(port)" : ""
        return "\(userPart)\(hostname)\(portPart)"
    }
}
