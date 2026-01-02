//
//  KeychainManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation
import Security

/// Manages sensitive credentials in the system Keychain
final class KeychainManager: Sendable {
    static let shared = KeychainManager()

    private let service = "com.xxf.KeyTerm"

    private init() {}

    // MARK: - Password Operations

    /// Save password for a host
    func savePassword(_ password: String, for host: Host) throws {
        let account = accountKey(for: host)
        let data = Data(password.utf8)

        // First try to update existing item
        let updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        var status = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            // Item doesn't exist, add new
            var addQuery = updateQuery
            addQuery[kSecValueData as String] = data
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// Get password for a host
    func getPassword(for host: Host) -> String? {
        let account = accountKey(for: host)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }

        return password
    }

    /// Delete password for a host
    func deletePassword(for host: Host) throws {
        let account = accountKey(for: host)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// Delete all passwords
    func deleteAll() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]

        let status = SecItemDelete(query as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    // MARK: - Passphrase Operations

    /// Save passphrase for a key file
    func savePassphrase(_ passphrase: String, forKeyPath keyPath: String) throws {
        let account = "passphrase:\(keyPath)"
        let data = Data(passphrase.utf8)

        let updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        var status = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            var addQuery = updateQuery
            addQuery[kSecValueData as String] = data
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// Get passphrase for a key file
    func getPassphrase(forKeyPath keyPath: String) -> String? {
        let account = "passphrase:\(keyPath)"

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let passphrase = String(data: data, encoding: .utf8) else {
            return nil
        }

        return passphrase
    }

    // MARK: - List Items

    /// List all stored items (for settings UI)
    func listItems() -> [KeychainItem] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let items = result as? [[String: Any]] else {
            return []
        }

        return items.compactMap { dict in
            guard let account = dict[kSecAttrAccount as String] as? String else {
                return nil
            }
            let createdAt = dict[kSecAttrCreationDate as String] as? Date
            return KeychainItem(account: account, createdAt: createdAt)
        }
    }

    // MARK: - Helpers

    private func accountKey(for host: Host) -> String {
        "\(host.user ?? "")@\(host.hostname):\(host.port)"
    }
}

// MARK: - Types

struct KeychainItem: Identifiable {
    let account: String
    let createdAt: Date?

    var id: String { account }
}

enum KeychainError: Error, LocalizedError {
    case unhandledError(status: OSStatus)

    var errorDescription: String? {
        switch self {
        case .unhandledError(let status):
            if let message = SecCopyErrorMessageString(status, nil) {
                return message as String
            }
            return "Keychain error: \(status)"
        }
    }
}
