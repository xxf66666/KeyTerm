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

    /// Whether iCloud Keychain sync is enabled
    var isSyncEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    private init() {}

    // MARK: - Password Operations

    /// Save password for a host
    func savePassword(_ password: String, for host: Host) throws {
        let account = accountKey(for: host)
        let data = Data(password.utf8)
        let sync = isSyncEnabled

        // First try to update existing item
        var updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if sync {
            updateQuery[kSecAttrSynchronizable as String] = kCFBooleanTrue
        }

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        var status = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            // Also try without synchronizable flag (item might exist in non-sync form)
            var fallbackQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account
            ]
            if !sync {
                fallbackQuery[kSecAttrSynchronizable as String] = kCFBooleanTrue
            }
            status = SecItemUpdate(fallbackQuery as CFDictionary, attributes as CFDictionary)
        }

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

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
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
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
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
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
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
        let sync = isSyncEnabled

        var updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if sync {
            updateQuery[kSecAttrSynchronizable as String] = kCFBooleanTrue
        }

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
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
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
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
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

    // MARK: - Sync Migration

    /// Migrate local keychain items to synchronizable (call on login)
    func migrateToSynchronizable() {
        let items = fetchAllItemsWithData()
        for (account, data) in items {
            // Delete local-only item
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any
            ]
            SecItemDelete(deleteQuery as CFDictionary)

            // Re-add as synchronizable
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrSynchronizable as String: kCFBooleanTrue as Any
            ]
            SecItemAdd(addQuery as CFDictionary, nil)
        }

        UserDefaults.standard.set(true, forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    /// Migrate synchronizable keychain items back to local (call on logout)
    func migrateToLocal() {
        let items = fetchAllItemsWithData()
        for (account, data) in items {
            // Delete synchronizable item
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: kCFBooleanTrue as Any
            ]
            SecItemDelete(deleteQuery as CFDictionary)

            // Re-add as local-only
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any
            ]
            SecItemAdd(addQuery as CFDictionary, nil)
        }

        UserDefaults.standard.set(false, forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    /// Fetch all items with their data for migration
    private func fetchAllItemsWithData() -> [(String, Data)] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let items = result as? [[String: Any]] else {
            return []
        }

        return items.compactMap { dict in
            guard let account = dict[kSecAttrAccount as String] as? String,
                  let data = dict[kSecValueData as String] as? Data else {
                return nil
            }
            return (account, data)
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
