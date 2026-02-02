//
//  KeychainManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// Keychain 凭据管理器 (KeychainManager)
// 基于 macOS Security 框架封装的钥匙串访问管理器。
// 负责 SSH 密码和密钥口令的安全存储、检索和删除。
//
// 存储策略：
// - 密码 key 格式: "user@hostname:port"（如 "root@192.168.1.1:22"）
// - 口令 key 格式: "passphrase:/path/to/key"（如 "passphrase:~/.ssh/id_rsa"）
// - Service 标识: "com.xxf.KeyTerm"
//
// 同步迁移：
// - 登录时调用 migrateToSynchronizable()，将本地条目迁移为 iCloud 同步条目
// - 登出时调用 migrateToLocal()，将同步条目迁移回本地条目
// - 迁移流程：读取全部 → 删除旧条目 → 以新同步属性重新添加
//
// 更新策略（savePassword / savePassphrase）：
// 1. 先尝试 SecItemUpdate 更新现有条目
// 2. 如果未找到（errSecItemNotFound），尝试翻转同步属性再更新
// 3. 如果仍未找到，使用 SecItemAdd 插入新条目
// ============================================================================

import Foundation
import Security

/// Keychain 凭据管理器
///
/// 使用 macOS Security 框架安全存储和检索 SSH 相关的敏感凭据。
/// 所有凭据以 `kSecClassGenericPassword` 类型存储在系统钥匙串中，
/// 支持 iCloud Keychain 同步（通过 `kSecAttrSynchronizable` 控制）。
///
/// - Note: 该类为 `Sendable`，线程安全。密码绝不存储在 SQLite 数据库或 UserDefaults 中。
/// - SeeAlso: `Host`（密码关联）、`Identity`（口令关联）
final class KeychainManager: Sendable {
    /// 全局共享实例（单例）
    static let shared = KeychainManager()

    /// Keychain 服务标识符，用于区分不同应用的条目
    private let service = "com.xxf.KeyTerm"

    /// 是否启用 iCloud Keychain 同步
    ///
    /// 从 UserDefaults 读取，登录/登出时由迁移方法自动更新。
    var isSyncEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    private init() {}

    // MARK: - 密码操作

    /// 保存主机的 SSH 密码到 Keychain
    ///
    /// 采用「更新优先」策略：
    /// 1. 尝试使用当前同步属性更新已有条目
    /// 2. 若未找到，翻转同步属性再尝试更新（处理同步状态切换的情况）
    /// 3. 若仍未找到，插入新条目
    ///
    /// - Parameter password: 要保存的密码明文
    /// - Parameter host: 关联的主机，用于生成 account key（格式: user@hostname:port）
    /// - Throws: `KeychainError.unhandledError` 当操作失败时抛出
    func savePassword(_ password: String, for host: Host) throws {
        let account = accountKey(for: host)
        let data = Data(password.utf8)
        let sync = isSyncEnabled

        // 第一步：构建查询字典，尝试更新已有条目
        var updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,       // 条目类型：通用密码
            kSecAttrService as String: service,                  // 服务标识
            kSecAttrAccount as String: account                   // 账户 key
        ]
        if sync {
            updateQuery[kSecAttrSynchronizable as String] = kCFBooleanTrue  // iCloud 同步标记
        }

        // 要更新的属性（密码数据）
        let attributes: [String: Any] = [
            kSecValueData as String: data                        // 密码数据（UTF-8 编码）
        ]

        var status = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            // 第二步：翻转同步属性尝试（处理从同步→本地或本地→同步的切换场景）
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
            // 第三步：条目完全不存在，插入新条目
            var addQuery = updateQuery
            addQuery[kSecValueData as String] = data
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// 获取主机的 SSH 密码
    ///
    /// 使用 `kSecAttrSynchronizableAny` 同时搜索本地和同步条目，
    /// 确保无论同步状态如何都能找到密码。
    ///
    /// - Parameter host: 目标主机
    /// - Returns: 密码明文，未找到时返回 nil
    func getPassword(for host: Host) -> String? {
        let account = accountKey(for: host)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,       // 条目类型
            kSecAttrService as String: service,                  // 服务标识
            kSecAttrAccount as String: account,                  // 账户 key
            kSecReturnData as String: true,                      // 返回密码数据
            kSecMatchLimit as String: kSecMatchLimitOne,         // 只返回一条
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny  // 搜索所有（本地+同步）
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

    /// 删除主机的 SSH 密码
    ///
    /// 使用 `kSecAttrSynchronizableAny` 确保同时清除本地和同步条目。
    ///
    /// - Parameter host: 目标主机
    /// - Throws: `KeychainError.unhandledError` 当操作失败时抛出（条目不存在不视为错误）
    func deletePassword(for host: Host) throws {
        let account = accountKey(for: host)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny  // 删除所有形式
        ]

        let status = SecItemDelete(query as CFDictionary)

        // errSecItemNotFound 不视为错误（幂等删除）
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// 删除本应用在 Keychain 中存储的所有密码和口令
    ///
    /// - Throws: `KeychainError.unhandledError` 当操作失败时抛出
    func deleteAll() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny  // 清除所有形式
        ]

        let status = SecItemDelete(query as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    // MARK: - 口令操作

    /// 保存密钥文件的口令 (Passphrase) 到 Keychain
    ///
    /// 采用与 `savePassword` 相同的「更新优先-回退-插入」策略。
    /// account key 格式为 `passphrase:/path/to/key`。
    ///
    /// - Parameter passphrase: 密钥口令明文
    /// - Parameter keyPath: 密钥文件的完整路径
    /// - Throws: `KeychainError.unhandledError` 当操作失败时抛出
    func savePassphrase(_ passphrase: String, forKeyPath keyPath: String) throws {
        let account = "passphrase:\(keyPath)"
        let data = Data(passphrase.utf8)
        let sync = isSyncEnabled

        // 构建更新查询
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

        // 先尝试更新
        var status = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            // 未找到则尝试翻转同步属性更新（处理同步状态切换）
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
            // 仍未找到则插入新条目
            var addQuery = updateQuery
            addQuery[kSecValueData as String] = data
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    /// 获取密钥文件的口令 (Passphrase)
    ///
    /// - Parameter keyPath: 密钥文件的完整路径
    /// - Returns: 口令明文，未找到时返回 nil
    func getPassphrase(forKeyPath keyPath: String) -> String? {
        let account = "passphrase:\(keyPath)"

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,                      // 返回口令数据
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

    // MARK: - 条目列表

    /// 列出所有已存储的 Keychain 条目
    ///
    /// 用于设置界面展示已保存的凭据列表。只返回条目的 account 和创建时间，
    /// 不返回实际密码数据。
    ///
    /// - Returns: Keychain 条目数组
    func listItems() -> [KeychainItem] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,                // 返回条目属性（不含密码数据）
            kSecMatchLimit as String: kSecMatchLimitAll,         // 返回所有匹配条目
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

    // MARK: - 同步迁移

    /// 将本地 Keychain 条目迁移为 iCloud 同步条目
    ///
    /// 在用户登录 iCloud 同步功能时调用。迁移流程：
    /// 1. 读取所有条目（含数据）
    /// 2. 逐条删除本地条目（kSecAttrSynchronizable = false）
    /// 3. 以同步属性（kSecAttrSynchronizable = true）重新插入
    /// 4. 更新 UserDefaults 中的同步开关状态
    ///
    /// - Note: 迁移过程中单条失败不会中断整体流程
    func migrateToSynchronizable() {
        let items = fetchAllItemsWithData()
        for (account, data) in items {
            // 删除本地条目
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any
            ]
            SecItemDelete(deleteQuery as CFDictionary)

            // 以同步属性重新添加
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrSynchronizable as String: kCFBooleanTrue as Any
            ]
            SecItemAdd(addQuery as CFDictionary, nil)
        }

        // 更新同步开关状态
        UserDefaults.standard.set(true, forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    /// 将 iCloud 同步 Keychain 条目迁移回本地条目
    ///
    /// 在用户登出 iCloud 同步功能时调用。迁移流程与 `migrateToSynchronizable()` 相反：
    /// 1. 读取所有条目（含数据）
    /// 2. 逐条删除同步条目（kSecAttrSynchronizable = true）
    /// 3. 以本地属性（kSecAttrSynchronizable = false）重新插入
    /// 4. 更新 UserDefaults 中的同步开关状态
    func migrateToLocal() {
        let items = fetchAllItemsWithData()
        for (account, data) in items {
            // 删除同步条目
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: kCFBooleanTrue as Any
            ]
            SecItemDelete(deleteQuery as CFDictionary)

            // 以本地属性重新添加
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecValueData as String: data,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any
            ]
            SecItemAdd(addQuery as CFDictionary, nil)
        }

        // 更新同步开关状态
        UserDefaults.standard.set(false, forKey: Constants.Auth.isKeychainSyncEnabledKey)
    }

    /// 读取所有 Keychain 条目及其数据
    ///
    /// 内部辅助方法，用于同步迁移。同时返回条目属性和密码数据，
    /// 使用 `kSecAttrSynchronizableAny` 搜索所有形式的条目。
    ///
    /// - Returns: (account, data) 元组数组
    private func fetchAllItemsWithData() -> [(String, Data)] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,                // 返回属性（获取 account）
            kSecReturnData as String: true,                      // 同时返回数据（获取密码）
            kSecMatchLimit as String: kSecMatchLimitAll,         // 返回所有匹配条目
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

    // MARK: - 辅助方法

    /// 根据主机信息生成 Keychain account key
    ///
    /// 格式: `user@hostname:port`（如 `root@192.168.1.1:22`）
    ///
    /// - Parameter host: 目标主机
    /// - Returns: account key 字符串
    private func accountKey(for host: Host) -> String {
        "\(host.user ?? "")@\(host.hostname):\(host.port)"
    }
}

// MARK: - 辅助类型

/// Keychain 条目信息（用于设置界面展示）
struct KeychainItem: Identifiable {
    /// 条目的 account key（如 "root@192.168.1.1:22" 或 "passphrase:~/.ssh/id_rsa"）
    let account: String
    /// 条目创建时间
    let createdAt: Date?

    /// 唯一标识符，使用 account 作为 ID
    var id: String { account }
}

/// Keychain 操作错误
enum KeychainError: Error, LocalizedError {
    /// Security 框架返回的未处理错误
    case unhandledError(status: OSStatus)

    /// 错误描述，优先使用 Security 框架提供的本地化消息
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
