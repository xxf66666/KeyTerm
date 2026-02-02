//
//  Identity.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 身份认证模型 (Identity Model)
// 表示一种 SSH 身份认证方式，支持三种类型：SSH Agent、密钥文件、密码。
// 密钥文件通过 Security-Scoped Bookmark 在沙盒环境中安全访问。
// 对应数据库表: identity（通过 IdentityRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// SSH 身份认证模型
///
/// 描述一种 SSH 登录所使用的身份认证方式。每个主机（`Host`）可通过
/// `identityId` 引用一个身份认证实例。密钥文件使用 macOS Security-Scoped
/// Bookmark 机制进行沙盒安全访问。
///
/// - Note: 实际的密码/口令不存储在此模型中，而是通过 `KeychainManager` 管理。
/// - SeeAlso: `IdentityRecord`、`IdentityRepository`、`BookmarkManager`
struct Identity: Codable, Identifiable, Hashable, Sendable {
    /// 身份唯一标识符
    var id: UUID
    /// 认证类型（SSH Agent / 密钥文件 / 密码）
    var type: IdentityType
    /// 密钥文件的 Security-Scoped Bookmark 数据，仅 keyfile 类型使用
    var keyPathBookmark: Data?
    /// 密钥文件的显示名称（如 "id_rsa"），便于 UI 展示
    var keyDisplayName: String?
    /// Keychain 中的引用标识，用于关联存储的凭据
    var keychainRef: String?
    /// 记录创建时间
    var createdAt: Date
    /// 最后更新时间
    var updatedAt: Date

    /// 身份认证类型枚举
    enum IdentityType: String, Codable, Sendable {
        /// SSH Agent 转发认证，使用系统 ssh-agent 管理的密钥
        case agent
        /// 密钥文件认证（如 id_rsa、id_ed25519），通过 Bookmark 访问文件
        case keyfile
        /// 密码认证，密码存储在 Keychain 中
        case password
    }

    /// 初始化身份认证实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter type: 认证类型
    /// - Parameter keyPathBookmark: 密钥文件 Bookmark 数据，默认 nil
    /// - Parameter keyDisplayName: 密钥文件显示名称，默认 nil
    /// - Parameter keychainRef: Keychain 引用标识，默认 nil
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter updatedAt: 更新时间，默认当前时间
    init(
        id: UUID = UUID(),
        type: IdentityType,
        keyPathBookmark: Data? = nil,
        keyDisplayName: String? = nil,
        keychainRef: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.keyPathBookmark = keyPathBookmark
        self.keyDisplayName = keyDisplayName
        self.keychainRef = keychainRef
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
