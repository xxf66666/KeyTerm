//
//  AuthProvider.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// AuthProvider — 认证提供者协议与类型定义
//
// 职责：
//   1. 定义认证提供者类型枚举（AuthProviderType），支持多种登录方式
//   2. 定义认证提供者协议（AuthProvider），规范登录/登出/凭据检查接口
//
// 设计说明：
//   - 使用协议抽象认证提供者，便于扩展新的登录方式（如 Google Sign-In）
//   - AuthState 通过协议与具体提供者交互，遵循依赖倒置原则
//   - 协议标记 Sendable，确保实现者可安全跨线程使用
//
// 关联组件：
//   - AppleAuthProvider：Apple 登录的具体实现
//   - AuthState：使用本协议与提供者交互
//   - AuthUser：signIn() 方法返回的用户模型
// ============================================================================

import Foundation

/// 认证提供者类型枚举，标识不同的第三方登录方式。
///
/// 用于持久化和恢复登录会话时标识用户使用的登录方式。
///
/// - Note: 遵循 `Codable` 以支持序列化，遵循 `Sendable` 以支持并发安全
enum AuthProviderType: String, Codable, Sendable {
    /// Sign in with Apple
    case apple
    /// Google Sign-In（预留，暂未实现）
    case google
}

/// 认证提供者协议，定义登录/登出/凭据检查的统一接口。
///
/// 所有认证提供者（Apple、Google 等）都必须遵循此协议，
/// 使得 `AuthState` 可以通过统一接口与不同提供者交互。
///
/// - Note: 标记 `Sendable`，要求所有实现者也是线程安全的
protocol AuthProvider: Sendable {
    /// 认证提供者的类型标识
    var providerType: AuthProviderType { get }

    /// 执行登录操作。
    ///
    /// 弹出对应的登录 UI（如 Apple 授权面板），等待用户完成授权后返回用户信息。
    ///
    /// - Returns: 登录成功的用户信息
    /// - Throws: `AuthError.cancelled`（用户取消）或其他认证错误
    func signIn() async throws -> AuthUser

    /// 执行登出操作。
    ///
    /// 清除认证提供者的服务端会话（如果需要）。
    /// 本地会话清除由 `AuthState` 负责。
    ///
    /// - Throws: 登出过程中的网络或服务端错误
    func signOut() async throws

    /// 检查指定用户的凭据是否仍然有效。
    ///
    /// 用于应用启动时验证之前保存的登录会话是否仍然可用。
    /// 例如，对于 Apple Sign-In，会检查用户是否在系统设置中撤销了授权。
    ///
    /// - Parameter userId: 用户标识符
    /// - Returns: 凭据是否有效
    func checkCredentialState(userId: String) async -> Bool
}
