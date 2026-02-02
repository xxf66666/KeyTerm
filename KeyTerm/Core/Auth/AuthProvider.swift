//
//  AuthProvider.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import Foundation

enum AuthProviderType: String, Codable, Sendable {
    case apple
    case google
}

protocol AuthProvider: Sendable {
    var providerType: AuthProviderType { get }
    func signIn() async throws -> AuthUser
    func signOut() async throws
    func checkCredentialState(userId: String) async -> Bool
}
