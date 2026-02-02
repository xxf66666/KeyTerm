//
//  AppleAuthProvider.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import AuthenticationServices
import Foundation

final class AppleAuthProvider: AuthProvider, @unchecked Sendable {
    let providerType: AuthProviderType = .apple

    func signIn() async throws -> AuthUser {
        try await withCheckedThrowingContinuation { continuation in
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]

            let controller = ASAuthorizationController(authorizationRequests: [request])
            let delegate = SignInDelegate(continuation: continuation)
            controller.delegate = delegate
            controller.presentationContextProvider = delegate

            // Retain delegate for the duration of the request
            objc_setAssociatedObject(controller, &SignInDelegate.associatedKey, delegate, .OBJC_ASSOCIATION_RETAIN)

            controller.performRequests()
        }
    }

    func signOut() async throws {
        // Apple Sign In doesn't require server-side sign out
    }

    func checkCredentialState(userId: String) async -> Bool {
        await withCheckedContinuation { continuation in
            ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userId) { state, _ in
                continuation.resume(returning: state == .authorized)
            }
        }
    }
}

// MARK: - SignInDelegate

private class SignInDelegate: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    nonisolated(unsafe) static var associatedKey: UInt8 = 0

    private let continuation: CheckedContinuation<AuthUser, Error>

    init(continuation: CheckedContinuation<AuthUser, Error>) {
        self.continuation = continuation
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first
            ?? ASPresentationAnchor()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            continuation.resume(throwing: AuthError.invalidCredential)
            return
        }

        let displayName: String?
        if let fullName = credential.fullName {
            let components = [fullName.givenName, fullName.familyName].compactMap { $0 }
            displayName = components.isEmpty ? nil : components.joined(separator: " ")
        } else {
            displayName = nil
        }

        let user = AuthUser(
            userId: credential.user,
            email: credential.email,
            displayName: displayName,
            provider: .apple
        )
        continuation.resume(returning: user)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            continuation.resume(throwing: AuthError.cancelled)
        } else {
            continuation.resume(throwing: AuthError.providerError(error.localizedDescription))
        }
    }
}

// MARK: - AuthError

enum AuthError: LocalizedError {
    case invalidCredential
    case cancelled
    case providerError(String)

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
