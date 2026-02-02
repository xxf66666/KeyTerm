//
//  PrivateKeyStore.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/3.
//

// =============================================================================
// 模块说明：私钥安全存储管理器
//
// 当用户的 SSH 私钥文件权限不符合 SSH 安全要求时（例如权限为 0o644），
// SSH 客户端会拒绝使用该密钥并报错 "Permissions are too open"。
// PrivateKeyStore 通过将私钥文件复制到应用内部的受控目录来解决此问题：
//
// 存储位置：~/Library/Application Support/KeyTerm/Keys/
// 目录权限：0o700（仅所有者可读写执行）
// 文件权限：0o600（仅所有者可读写）
//
// 文件命名规则：<Identity UUID>-<原始文件名>
//   例如："A1B2C3D4-E5F6-...-id_rsa"
//   UUID 前缀确保不同 Identity 的同名密钥文件不会冲突。
//
// 权限说明：
//   - 0o700 (rwx------): 目录权限，仅所有者可列出/创建/删除文件
//   - 0o600 (rw-------): 文件权限，仅所有者可读写，满足 SSH 的安全要求
//   - 这两个权限值是 OpenSSH 对私钥文件的最低安全要求
//
// 关联类型：BookmarkManager, IdentityRepository, AppState（修复私钥权限流程）
// =============================================================================

import Foundation

/// 私钥安全存储管理器，将权限不安全的私钥复制到应用受控目录并设置正确权限。
///
/// 单例模式，通过 `PrivateKeyStore.shared` 访问。
/// 标记为 `Sendable` 表示可在并发上下文中安全使用。
final class PrivateKeyStore: Sendable {
    /// 全局唯一实例
    static let shared = PrivateKeyStore()

    /// 文件管理器实例，用于文件操作
    private let fileManager = FileManager.default

    private init() {}

    /// 将私钥文件导入到应用安全存储目录。
    ///
    /// 流程：
    /// 1. 确保目标目录存在且权限正确（0o700）
    /// 2. 生成不冲突的文件名（UUID + 原始文件名）
    /// 3. 如果目标位置已有同名文件则先删除（支持覆盖导入）
    /// 4. 复制文件到目标位置
    /// 5. 设置文件权限为 0o600（仅所有者可读写）
    ///
    /// - Parameter sourceURL: 源私钥文件的 URL（需要有读取权限）
    /// - Parameter identityId: 关联的 Identity 唯一标识，用于文件名前缀防冲突
    /// - Parameter displayName: 显示名称，用于生成文件名；为 nil 时使用源文件名
    /// - Returns: 导入后的文件 URL（位于应用安全存储目录内）
    /// - Throws: 文件操作失败时抛出系统错误
    func importKey(from sourceURL: URL, identityId: UUID, displayName: String?) throws -> URL {
        // 确保存储目录存在
        let targetDirectory = try ensureDirectory()

        // 生成安全的文件名：UUID-原始文件名
        let safeName = sanitizedFileName(displayName ?? sourceURL.lastPathComponent)
        let fileName = "\(identityId.uuidString)-\(safeName)"
        let destinationURL = targetDirectory.appendingPathComponent(fileName)

        // 如果目标位置已有同名文件，先删除（支持重复导入/更新）
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        // 复制源文件到目标位置
        try fileManager.copyItem(at: sourceURL, to: destinationURL)

        // 设置文件权限为 0o600 (rw-------)，满足 SSH 对私钥文件的安全要求
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destinationURL.path)

        return destinationURL
    }

    /// 删除指定身份对应的应用内私钥文件（若存在）。
    ///
    /// 仅会删除存储在应用 Key 目录下、文件名前缀匹配 identityId 的文件。
    /// 如果目录不存在或文件不存在，直接返回。
    ///
    /// - Parameter identityId: Identity 唯一标识
    func removeKeys(for identityId: UUID) {
        let keyFolder = keyDirectoryURL()
        guard fileManager.fileExists(atPath: keyFolder.path) else { return }

        let prefix = identityId.uuidString + "-"
        guard let files = try? fileManager.contentsOfDirectory(
            at: keyFolder,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        for url in files where url.lastPathComponent.hasPrefix(prefix) {
            try? fileManager.removeItem(at: url)
        }
    }

    /// 确保私钥存储目录存在，不存在时自动创建并设置权限。
    ///
    /// 目录路径：~/Library/Application Support/KeyTerm/Keys/
    /// 目录权限：0o700 (rwx------) 仅所有者可访问，防止其他用户列出或读取密钥文件。
    ///
    /// - Returns: 私钥存储目录的 URL
    /// - Throws: 目录创建或权限设置失败时抛出系统错误
    private func ensureDirectory() throws -> URL {
        let keyFolder = keyDirectoryURL()

        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: keyFolder.path, isDirectory: &isDirectory) {
            if !isDirectory.boolValue {
                throw NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileWriteFileExistsError,
                    userInfo: [NSFilePathErrorKey: keyFolder.path]
                )
            }
        } else {
            // 创建目录（withIntermediateDirectories: true 会自动创建中间路径）
            try fileManager.createDirectory(
                at: keyFolder,
                withIntermediateDirectories: true
            )
        }

        // 设置目录权限为 0o700 (rwx------)，仅所有者可访问
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: keyFolder.path)
        return keyFolder
    }

    /// 私钥存储目录路径（不创建目录）。
    private func keyDirectoryURL() -> URL {
        let appSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        let appFolder = appSupport.appendingPathComponent("KeyTerm", isDirectory: true)
        return appFolder.appendingPathComponent("Keys", isDirectory: true)
    }

    /// 清理文件名，去除首尾空白字符，空字符串时使用默认名称。
    ///
    /// - Parameter name: 原始文件名
    /// - Returns: 安全的文件名，不会为空
    private func sanitizedFileName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "private_key" : trimmed
    }
}
