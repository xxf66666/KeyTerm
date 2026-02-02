//
//  AuthState.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// AuthState — 认证状态管理器
//
// 职责：
//   1. 管理用户的登录/登出状态和当前用户信息
//   2. 持久化会话信息到 UserDefaults（userId、email、displayName、provider）
//   3. 应用启动时恢复会话（检查凭据是否仍然有效）
//   4. 处理 Sign in with Apple 的授权结果
//   5. 登录/登出时联动 SyncEngine（启用/禁用 iCloud 同步）
//
// Sign in with Apple 流程：
//   1. 用户点击 SignInWithAppleButton → 系统弹出授权面板
//   2. 用户同意授权 → 系统返回 ASAuthorization（含 credential）
//   3. handleSignInResult() 解析 credential → 构建 AuthUser
//   4. 持久化用户信息到 UserDefaults
//   5. 启用 SyncEngine（创建 Zone、Subscription、全量同步）
//   6. 注册远程推送通知（接收 CloudKit 变更通知）
//
// 会话恢复流程（App 启动时）：
//   1. 从 UserDefaults 读取 userId 和 provider
//   2. 调用对应 AuthProvider.checkCredentialState() 验证凭据有效性
//   3. 有效 → 恢复 currentUser；无效 → 清除持久化数据
//
// 副作用说明：
//   - 登录成功：启用 SyncEngine + 注册远程通知
//   - 登出：禁用 SyncEngine + 清除所有持久化会话数据
//
// 线程要求：
//   - 标记 @MainActor，所有属性变更在主线程，保证 UI 观察安全
//   - 使用 @Observable 宏，SwiftUI 视图可直接绑定
//
// 关联组件：
//   - AppleAuthProvider：执行 Sign in with Apple 的底层授权操作
//   - SyncEngine：登录后启用，登出后禁用
//   - AuthUser：当前登录用户的数据模型
//   - Constants.Auth：UserDefaults 存储键名常量
// ============================================================================

import AuthenticationServices
import Foundation

/// 认证状态管理器，管理用户的登录/登出生命周期。
///
/// 通过 `@Observable` 宏使 SwiftUI 视图可以直接观察状态变化：
/// - `currentUser`：当前登录的用户信息
/// - `isLoggedIn`：是否已登录（计算属性）
/// - `isSigningIn`：是否正在进行登录操作
/// - `signInError`：最近一次登录错误的描述
///
/// 登录成功后会自动触发以下副作用：
/// 1. 启用 `SyncEngine`（开始 iCloud 同步）
/// 2. 注册远程推送通知（接收 CloudKit 变更通知）
///
/// - Note: 通过 `AuthState.shared` 单例访问
@Observable
@MainActor
final class AuthState {
    /// 全局单例实例
    static let shared = AuthState()

    /// 当前登录的用户信息，nil 表示未登录
    private(set) var currentUser: AuthUser?
    /// 是否正在执行登录操作（用于 UI 显示加载状态）
    private(set) var isSigningIn = false
    /// 最近一次登录错误的描述信息，供 UI 显示错误提示
    var signInError: String?

    /// 是否已登录（计算属性，基于 currentUser 是否为 nil）
    var isLoggedIn: Bool { currentUser != nil }

    /// Apple 登录提供者实例
    private let appleProvider = AppleAuthProvider()

    /// 私有初始化，确保单例模式
    private init() {}

    // MARK: - 会话恢复

    /// 从 UserDefaults 恢复之前的登录会话。
    ///
    /// 应在应用启动时调用。流程：
    /// 1. 从 UserDefaults 读取 userId 和 provider 类型
    /// 2. 调用对应 AuthProvider 的 `checkCredentialState()` 验证凭据是否仍然有效
    /// 3. 凭据有效 → 恢复 `currentUser`
    /// 4. 凭据无效 → 清除持久化数据（用户需要重新登录）
    ///
    /// - Note: 对于 Sign in with Apple，凭据可能在用户于系统设置中撤销授权后失效
    func restoreSession() async {
        let defaults = UserDefaults.standard
        // 读取持久化的用户信息
        guard let userId = defaults.string(forKey: Constants.Auth.userIdKey),
              let providerRaw = defaults.string(forKey: Constants.Auth.providerKey),
              let provider = AuthProviderType(rawValue: providerRaw) else {
            return
        }

        // 向对应的认证提供者验证凭据是否仍然有效
        let authProvider = self.provider(for: provider)
        let isValid = await authProvider.checkCredentialState(userId: userId)
        guard isValid else {
            // 凭据已失效（例如用户在系统设置中撤销了授权），清除本地会话
            clearPersistedSession()
            return
        }

        // 凭据有效，恢复用户信息
        currentUser = AuthUser(
            userId: userId,
            email: defaults.string(forKey: Constants.Auth.userEmailKey),
            displayName: defaults.string(forKey: Constants.Auth.userDisplayNameKey),
            provider: provider
        )
    }

    // MARK: - 登录

    /// 处理 SwiftUI `SignInWithAppleButton` 的授权回调结果。
    ///
    /// 流程：
    /// 1. 设置 `isSigningIn = true`，清除之前的错误
    /// 2. 从 `ASAuthorization` 中提取 `ASAuthorizationAppleIDCredential`
    /// 3. 解析用户信息（userId、email、fullName）
    /// 4. 构建 `AuthUser` 并设为 `currentUser`
    /// 5. 持久化会话到 UserDefaults
    /// 6. **副作用**：启用 SyncEngine（创建 Zone、Subscription、全量同步）
    /// 7. **副作用**：注册远程推送通知
    ///
    /// - Note: Apple 仅在首次授权时返回 email 和 fullName，后续登录这些字段为 nil。
    ///         因此需要在首次登录时持久化这些信息。
    ///
    /// - Parameter result: `SignInWithAppleButton` 的 `onCompletion` 回调结果
    func handleSignInResult(_ result: Result<ASAuthorization, Error>) async {
        isSigningIn = true
        signInError = nil
        defer { isSigningIn = false }

        switch result {
        case .success(let authorization):
            // 从授权结果中提取 Apple ID 凭据
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                signInError = "Invalid credential received"
                return
            }

            // 解析用户全名（Apple 仅在首次授权时提供）
            let displayName: String?
            if let fullName = credential.fullName {
                let components = [fullName.givenName, fullName.familyName].compactMap { $0 }
                displayName = components.isEmpty ? nil : components.joined(separator: " ")
            } else {
                displayName = nil
            }

            // 构建用户模型
            let user = AuthUser(
                userId: credential.user,
                email: credential.email,
                displayName: displayName,
                provider: .apple
            )

            currentUser = user
            // 持久化会话信息到 UserDefaults
            persistSession(user)
            // 副作用：启用 iCloud 同步
            await SyncEngine.shared.enable()
            // 副作用：注册远程推送通知以接收 CloudKit 变更通知
            NSApplication.shared.registerForRemoteNotifications()

        case .failure(let error):
            // 用户主动取消不算错误，不显示提示
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return
            }
            signInError = error.localizedDescription
        }
    }

    /// 以编程方式触发 Sign in with Apple（作为备用登录方式）。
    ///
    /// 与 `handleSignInResult` 的区别：
    /// - 此方法通过 `AppleAuthProvider.signIn()` 编程式创建授权请求
    /// - `handleSignInResult` 处理 SwiftUI `SignInWithAppleButton` 的回调
    /// - 两者最终效果相同：登录 → 持久化 → 启用同步 → 注册通知
    ///
    /// - Note: 如果用户取消授权（`AuthError.cancelled`），会静默处理不显示错误
    func signInWithApple() async {
        isSigningIn = true
        signInError = nil
        defer { isSigningIn = false }

        do {
            let user = try await appleProvider.signIn()
            currentUser = user
            persistSession(user)
            // 副作用：启用 iCloud 同步
            await SyncEngine.shared.enable()
            // 副作用：注册远程推送通知
            NSApplication.shared.registerForRemoteNotifications()
        } catch {
            // 用户取消不显示错误
            if case AuthError.cancelled = error { return }
            signInError = error.localizedDescription
        }
    }

    // MARK: - 登出

    /// 登出当前用户。
    ///
    /// 流程：
    /// 1. **副作用**：禁用 SyncEngine（停止同步、清除 Change Token）
    /// 2. 清除 `currentUser`
    /// 3. 清除 UserDefaults 中的所有持久化会话数据
    ///
    /// - Note: 登出不会删除本地数据或云端数据，仅停止同步和清除登录状态
    func signOut() async {
        // 副作用：禁用 iCloud 同步
        await SyncEngine.shared.disable()
        currentUser = nil
        clearPersistedSession()
    }

    // MARK: - 私有方法

    /// 根据认证提供者类型返回对应的 AuthProvider 实例。
    ///
    /// - Parameter type: 认证提供者类型
    /// - Returns: 对应的 AuthProvider 实现
    ///
    /// - Note: Google 提供者暂未实现，当前使用 appleProvider 作为占位
    private func provider(for type: AuthProviderType) -> any AuthProvider {
        switch type {
        case .apple: return appleProvider
        case .google: return appleProvider // 占位：未来 Google 登录提供者
        }
    }

    /// 将用户会话信息持久化到 UserDefaults。
    ///
    /// 保存的字段：userId、email、displayName、provider
    /// 用于应用重启时通过 `restoreSession()` 恢复登录状态。
    ///
    /// - Parameter user: 要持久化的用户信息
    private func persistSession(_ user: AuthUser) {
        let defaults = UserDefaults.standard
        defaults.set(user.userId, forKey: Constants.Auth.userIdKey)
        defaults.set(user.email, forKey: Constants.Auth.userEmailKey)
        defaults.set(user.displayName, forKey: Constants.Auth.userDisplayNameKey)
        defaults.set(user.provider.rawValue, forKey: Constants.Auth.providerKey)
    }

    /// 清除 UserDefaults 中所有与登录会话相关的持久化数据。
    ///
    /// 清除范围：userId、email、displayName、provider、lastSyncDate、serverChangeToken
    private func clearPersistedSession() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Constants.Auth.userIdKey)
        defaults.removeObject(forKey: Constants.Auth.userEmailKey)
        defaults.removeObject(forKey: Constants.Auth.userDisplayNameKey)
        defaults.removeObject(forKey: Constants.Auth.providerKey)
        defaults.removeObject(forKey: Constants.Auth.lastSyncDateKey)
        defaults.removeObject(forKey: Constants.Auth.serverChangeTokenKey)
    }
}
