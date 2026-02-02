//
//  AuthState.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import AuthenticationServices
import Foundation

@Observable
@MainActor
final class AuthState {
    static let shared = AuthState()

    private(set) var currentUser: AuthUser?
    private(set) var isSigningIn = false
    var signInError: String?

    var isLoggedIn: Bool { currentUser != nil }

    private let appleProvider = AppleAuthProvider()

    private init() {}

    // MARK: - Session Persistence

    func restoreSession() async {
        let defaults = UserDefaults.standard
        guard let userId = defaults.string(forKey: Constants.Auth.userIdKey),
              let providerRaw = defaults.string(forKey: Constants.Auth.providerKey),
              let provider = AuthProviderType(rawValue: providerRaw) else {
            return
        }

        let authProvider = self.provider(for: provider)
        let isValid = await authProvider.checkCredentialState(userId: userId)
        guard isValid else {
            clearPersistedSession()
            return
        }

        currentUser = AuthUser(
            userId: userId,
            email: defaults.string(forKey: Constants.Auth.userEmailKey),
            displayName: defaults.string(forKey: Constants.Auth.userDisplayNameKey),
            provider: provider
        )
    }

    // MARK: - Sign In

    /// Handle the result from SignInWithAppleButton's onCompletion
    func handleSignInResult(_ result: Result<ASAuthorization, Error>) async {
        isSigningIn = true
        signInError = nil
        defer { isSigningIn = false }

        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                signInError = "Invalid credential received"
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

            currentUser = user
            persistSession(user)
            await SyncEngine.shared.enable()
            NSApplication.shared.registerForRemoteNotifications()

        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                // User cancelled, don't show error
                return
            }
            signInError = error.localizedDescription
        }
    }

    /// Programmatic sign in with Apple (fallback)
    func signInWithApple() async {
        isSigningIn = true
        signInError = nil
        defer { isSigningIn = false }

        do {
            let user = try await appleProvider.signIn()
            currentUser = user
            persistSession(user)
            await SyncEngine.shared.enable()
            NSApplication.shared.registerForRemoteNotifications()
        } catch {
            if case AuthError.cancelled = error { return }
            signInError = error.localizedDescription
        }
    }

    // MARK: - Sign Out

    func signOut() async {
        await SyncEngine.shared.disable()
        currentUser = nil
        clearPersistedSession()
    }

    // MARK: - Private

    private func provider(for type: AuthProviderType) -> any AuthProvider {
        switch type {
        case .apple: return appleProvider
        case .google: return appleProvider // placeholder for future Google provider
        }
    }

    private func persistSession(_ user: AuthUser) {
        let defaults = UserDefaults.standard
        defaults.set(user.userId, forKey: Constants.Auth.userIdKey)
        defaults.set(user.email, forKey: Constants.Auth.userEmailKey)
        defaults.set(user.displayName, forKey: Constants.Auth.userDisplayNameKey)
        defaults.set(user.provider.rawValue, forKey: Constants.Auth.providerKey)
    }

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
