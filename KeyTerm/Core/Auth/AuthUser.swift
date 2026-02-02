//
//  AuthUser.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import Foundation

struct AuthUser: Codable, Sendable, Equatable {
    let userId: String
    let email: String?
    let displayName: String?
    let provider: AuthProviderType
}
