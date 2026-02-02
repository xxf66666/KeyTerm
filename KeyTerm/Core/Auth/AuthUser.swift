//
//  AuthUser.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// AuthUser — 已认证用户数据模型
//
// 职责：
//   表示当前登录的用户信息，作为 AuthState.currentUser 的数据类型。
//   由 AuthProvider.signIn() 构建，由 AuthState 持久化到 UserDefaults。
//
// 字段说明：
//   - userId：认证提供者的用户唯一标识符（Apple: ASAuthorizationAppleIDCredential.user）
//   - email：用户邮箱（可选，Apple 仅在首次授权时提供，且用户可选择隐藏）
//   - displayName：用户显示名称（可选，Apple 仅在首次授权时提供）
//   - provider：认证提供者类型（.apple 或 .google）
//
// 设计说明：
//   - 遵循 Codable 以支持序列化（虽然当前通过 UserDefaults 逐字段存储）
//   - 遵循 Sendable 以支持跨 Actor 传递
//   - 遵循 Equatable 以支持状态变更检测
//   - 使用 let（不可变属性），创建后不可修改
//
// 关联组件：
//   - AuthState：持有和管理 AuthUser 实例
//   - AuthProvider：signIn() 方法返回 AuthUser
//   - AppleAuthProvider / SignInDelegate：构建 AuthUser 实例
// ============================================================================

import Foundation

/// 已认证用户的数据模型，包含用户标识、邮箱、显示名称和认证提供者信息。
///
/// 由认证提供者在登录成功后创建，存储在 `AuthState.currentUser` 中。
/// 应用启动时通过 `AuthState.restoreSession()` 从 UserDefaults 恢复。
///
/// - Note: 所有属性均为 `let`（不可变），确保线程安全和数据一致性
struct AuthUser: Codable, Sendable, Equatable {
    /// 认证提供者分配的用户唯一标识符。
    /// 对于 Apple Sign-In，对应 `ASAuthorizationAppleIDCredential.user`，
    /// 该值在同一开发者账号下的所有应用间保持一致。
    let userId: String

    /// 用户邮箱地址（可选）。
    /// Apple Sign-In 仅在首次授权时提供，且用户可以选择"隐藏我的邮箱"
    /// （此时 Apple 会提供一个中转邮箱地址）。
    let email: String?

    /// 用户显示名称（可选）。
    /// Apple Sign-In 仅在首次授权时提供全名信息，后续登录此字段为 nil。
    /// 因此需要在首次登录时将其持久化。
    let displayName: String?

    /// 用户使用的认证提供者类型（如 `.apple` 或 `.google`）。
    /// 用于在会话恢复时确定应调用哪个 AuthProvider 进行凭据验证。
    let provider: AuthProviderType
}
