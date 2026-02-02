//
//  AppleAuthProvider.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// AppleAuthProvider — Sign in with Apple 认证提供者
//
// 职责：
//   1. 实现 AuthProvider 协议，提供 Sign in with Apple 的登录/登出/凭据检查功能
//   2. 通过 ASAuthorizationController 发起授权请求
//   3. 使用 SignInDelegate 处理授权回调，桥接到 async/await
//
// Sign in with Apple 流程：
//   1. 创建 ASAuthorizationAppleIDRequest，请求 fullName 和 email 作用域
//   2. 创建 ASAuthorizationController 并设置 delegate 和 presentationContextProvider
//   3. 调用 performRequests() 弹出系统授权面板
//   4. 用户同意 → delegate 收到 credential → 构建 AuthUser → 通过 continuation 返回
//   5. 用户取消或出错 → delegate 收到 error → 通过 continuation 抛出 AuthError
//
// delegate 生命周期管理：
//   - SignInDelegate 通过 objc_setAssociatedObject 关联到 controller 上
//   - 这确保 delegate 在授权请求完成前不会被 ARC 释放
//   - controller 被释放时 delegate 也会自动释放
//
// 线程说明：
//   - 标记 @unchecked Sendable，因为 ASAuthorizationController 需要在主线程操作
//   - signIn() 使用 withCheckedThrowingContinuation 桥接回调到 async/await
//
// 关联组件：
//   - AuthState：调用本类执行登录操作
//   - AuthProvider：本类遵循的协议
//   - AuthUser：登录成功后返回的用户模型
//   - AuthError：登录失败时抛出的错误类型
// ============================================================================

import AuthenticationServices
import Foundation

/// Sign in with Apple 认证提供者，实现 `AuthProvider` 协议。
///
/// 通过 `ASAuthorizationController` 发起系统级的 Apple ID 授权请求，
/// 使用 `SignInDelegate` 桥接回调模式到 async/await。
///
/// - Note: 标记 `@unchecked Sendable`，因 `ASAuthorizationController` 内部需要主线程操作
final class AppleAuthProvider: AuthProvider, @unchecked Sendable {
    /// 认证提供者类型标识
    let providerType: AuthProviderType = .apple

    /// 发起 Sign in with Apple 授权请求。
    ///
    /// 流程：
    /// 1. 创建 `ASAuthorizationAppleIDRequest`，请求 fullName 和 email 作用域
    /// 2. 创建 `ASAuthorizationController` 并配置 delegate
    /// 3. 通过 `objc_setAssociatedObject` 将 delegate 绑定到 controller（防止 ARC 提前释放）
    /// 4. 调用 `performRequests()` 弹出系统授权面板
    /// 5. 等待用户操作完成后通过 continuation 返回结果
    ///
    /// - Returns: 登录成功的用户信息
    /// - Throws: `AuthError.cancelled`（用户取消）、`AuthError.invalidCredential`（凭据无效）
    ///           或 `AuthError.providerError`（其他错误）
    func signIn() async throws -> AuthUser {
        try await withCheckedThrowingContinuation { continuation in
            // 创建 Apple ID 授权请求，指定需要获取的用户信息范围
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]

            let controller = ASAuthorizationController(authorizationRequests: [request])
            // 创建 delegate，通过 continuation 桥接回调到 async/await
            let delegate = SignInDelegate(continuation: continuation)
            controller.delegate = delegate
            controller.presentationContextProvider = delegate

            // 将 delegate 关联到 controller 上，确保在授权请求完成前不被 ARC 释放
            // 使用 OBJC_ASSOCIATION_RETAIN 策略强引用 delegate
            objc_setAssociatedObject(controller, &SignInDelegate.associatedKey, delegate, .OBJC_ASSOCIATION_RETAIN)

            // 弹出系统授权面板
            controller.performRequests()
        }
    }

    /// 登出操作。
    ///
    /// Sign in with Apple 不需要服务端登出操作——
    /// 用户可以在"系统设置 → Apple ID → 密码与安全性"中撤销应用授权。
    /// 本地登出仅需清除 AuthState 中的会话数据即可。
    ///
    /// - Throws: 无（当前实现为空操作）
    func signOut() async throws {
        // Apple Sign In 不需要服务端登出
    }

    /// 检查指定用户的 Apple ID 凭据是否仍然有效。
    ///
    /// 通过 `ASAuthorizationAppleIDProvider.getCredentialState()` 查询：
    /// - `.authorized`：凭据有效，用户仍授权本应用
    /// - `.revoked`：用户已在系统设置中撤销授权
    /// - `.notFound`：未找到对应的授权记录
    ///
    /// 用于应用启动时的会话恢复（`AuthState.restoreSession()`）。
    ///
    /// - Parameter userId: Apple ID 用户标识符（`ASAuthorizationAppleIDCredential.user`）
    /// - Returns: 凭据是否仍然有效
    func checkCredentialState(userId: String) async -> Bool {
        await withCheckedContinuation { continuation in
            ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userId) { state, _ in
                continuation.resume(returning: state == .authorized)
            }
        }
    }
}

// MARK: - 授权回调代理

/// ASAuthorizationController 的代理，负责处理 Sign in with Apple 的授权回调。
///
/// 同时实现 `ASAuthorizationControllerDelegate`（接收授权结果）和
/// `ASAuthorizationControllerPresentationContextProviding`（提供展示窗口）。
///
/// 通过 `CheckedContinuation` 将基于回调的授权流程桥接到 async/await 模式。
///
/// - Note: 生命周期由 `objc_setAssociatedObject` 管理，与 `ASAuthorizationController` 绑定
private class SignInDelegate: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    /// 用于 `objc_setAssociatedObject` 的关联键
    nonisolated(unsafe) static var associatedKey: UInt8 = 0

    /// async/await 的 continuation，用于桥接回调结果
    private let continuation: CheckedContinuation<AuthUser, Error>

    /// 初始化代理。
    ///
    /// - Parameter continuation: async/await 的 continuation，授权完成后通过它返回结果
    init(continuation: CheckedContinuation<AuthUser, Error>) {
        self.continuation = continuation
    }

    /// 提供授权面板的展示锚点窗口。
    ///
    /// 优先级：keyWindow → mainWindow → 第一个窗口 → 新建空窗口
    ///
    /// - Parameter controller: 授权控制器
    /// - Returns: 用于展示授权面板的窗口
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first
            ?? ASPresentationAnchor()
    }

    /// 授权成功的回调。
    ///
    /// 流程：
    /// 1. 从 authorization 中提取 `ASAuthorizationAppleIDCredential`
    /// 2. 解析用户全名（givenName + familyName）
    /// 3. 构建 `AuthUser` 模型
    /// 4. 通过 continuation 返回用户信息
    ///
    /// - Note: email 和 fullName 仅在用户首次授权时返回，后续登录为 nil
    ///
    /// - Parameters:
    ///   - controller: 授权控制器
    ///   - authorization: 授权结果
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        // 确保凭据类型正确
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            continuation.resume(throwing: AuthError.invalidCredential)
            return
        }

        // 解析全名（仅首次授权时 Apple 提供全名信息）
        let displayName: String?
        if let fullName = credential.fullName {
            let components = [fullName.givenName, fullName.familyName].compactMap { $0 }
            displayName = components.isEmpty ? nil : components.joined(separator: " ")
        } else {
            displayName = nil
        }

        // 构建用户模型并通过 continuation 返回
        let user = AuthUser(
            userId: credential.user,
            email: credential.email,
            displayName: displayName,
            provider: .apple
        )
        continuation.resume(returning: user)
    }

    /// 授权失败的回调。
    ///
    /// 区分用户主动取消和其他错误：
    /// - 用户取消（`.canceled`）→ 抛出 `AuthError.cancelled`
    /// - 其他错误 → 抛出 `AuthError.providerError`，包含错误描述
    ///
    /// - Parameters:
    ///   - controller: 授权控制器
    ///   - error: 授权错误
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            // 用户主动取消，使用专用错误类型（AuthState 会静默处理）
            continuation.resume(throwing: AuthError.cancelled)
        } else {
            // 其他错误，包装错误描述
            continuation.resume(throwing: AuthError.providerError(error.localizedDescription))
        }
    }
}

// MARK: - 认证错误类型

/// 认证过程中可能出现的错误类型。
///
/// 遵循 `LocalizedError` 协议，提供用户可读的错误描述。
enum AuthError: LocalizedError {
    /// 授权返回的凭据类型无效（非 ASAuthorizationAppleIDCredential）
    case invalidCredential
    /// 用户主动取消了授权操作
    case cancelled
    /// 认证提供者返回的错误，包含原始错误描述
    case providerError(String)

    /// 用户可读的错误描述
    var errorDescription: String? {
        switch self {
        case .invalidCredential:
            return "Invalid credential received"
        case .cancelled:
            return "Sign in was cancelled"
        case .providerError(let message):
            return message
        }
    }
}
