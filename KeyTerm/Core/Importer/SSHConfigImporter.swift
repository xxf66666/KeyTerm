//
//  SSHConfigImporter.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// ============================================================================
// SSH 配置导入器模块
// ============================================================================
// 本文件负责将 SSHConfigParser 解析出的配置条目导入到应用数据库中。
// 是 SSH 配置导入功能的上层业务逻辑层。
//
// 导入流程：
//   1. 调用 SSHConfigParser 解析配置文件
//   2. 遍历每个配置条目，逐一导入：
//      a. 跳过通配符主机（含 * 或 ? 的 Host 别名）
//      b. 查重：检查数据库中是否已存在同名主机
//      c. 解析 Identity：检查私钥文件是否存在，关联或创建 Identity
//      d. 转换为 Host 模型并保存到数据库
//   3. 返回导入结果统计（成功/跳过/错误）
//
// 关联组件：
//   - SSHConfigParser: 配置文件文本解析
//   - HostRepository: 主机数据持久化
//   - IdentityRepository: 身份（私钥）数据持久化
//   - BookmarkManager: 安全域书签管理
//
// 线程安全：标记为 Sendable，异步方法通过 async/await 调度
// ============================================================================

import Foundation

// MARK: - 导入结果数据模型

/// SSH 配置导入结果
///
/// 汇总一次导入操作的统计信息。
/// 遵循 `Sendable` 以支持跨线程传递。
struct ImportResult: Sendable {
    /// 成功导入的主机数量
    var imported: Int
    /// 被跳过的条目数量（通配符主机或已存在的主机）
    var skipped: Int
    /// 导入失败的条目：(主机别名, 错误描述)
    var errors: [(String, String)]

    /// 处理的条目总数（导入 + 跳过 + 错误）
    var total: Int {
        imported + skipped + errors.count
    }

    /// 是否存在导入错误
    var hasErrors: Bool {
        !errors.isEmpty
    }
}

// MARK: - SSH 配置导入器

/// SSH 配置导入器
///
/// 将解析后的 SSH 配置条目导入到应用数据库中。
/// 提供三种导入入口：指定文件、默认文件（~/.ssh/config）、文本内容。
///
/// ## 导入策略
/// - **通配符主机**：包含 `*` 或 `?` 的 Host 别名会被跳过，
///   因为它们通常是模式匹配规则（如 "web-*"），不适合作为具体主机导入
/// - **重复检测**：默认跳过与数据库中已有主机同名的条目，
///   可通过 `overwriteExisting` 参数覆盖此行为
/// - **身份解析**：自动为引用了 IdentityFile 的条目创建 Identity 记录，
///   但由于沙盒限制，无法自动创建安全域书签，需用户后续手动选择文件
///
/// ## 线程安全
/// 标记为 `Sendable`，所有方法为静态方法，数据库操作通过 Repository 层保证线程安全。
final class SSHConfigImporter: Sendable {

    // MARK: - 公开接口

    /// 从指定文件导入 SSH 配置
    ///
    /// 完整流程：解析文件 -> 逐条导入 -> 返回结果
    ///
    /// - Parameters:
    ///   - url: SSH 配置文件的 URL
    ///   - overwriteExisting: 是否覆盖已存在的同名主机，默认 false
    /// - Returns: 导入结果统计
    /// - Throws: `SSHConfigParseError` 文件解析失败时抛出
    static func importConfig(
        from url: URL,
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        // 第一步：解析配置文件
        let entries = try SSHConfigParser.parse(fileURL: url)

        // 第二步：逐条导入
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    /// 从默认位置（~/.ssh/config）导入 SSH 配置
    ///
    /// 便捷方法，自动定位到用户的默认 SSH 配置文件。
    ///
    /// - Parameter overwriteExisting: 是否覆盖已存在的同名主机，默认 false
    /// - Returns: 导入结果统计
    /// - Throws: `SSHConfigParseError` 文件解析失败时抛出
    static func importDefaultConfig(
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        let entries = try SSHConfigParser.parseDefault()
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    /// 从文本内容导入 SSH 配置
    ///
    /// 适用于用户直接粘贴配置文本的场景。
    ///
    /// - Parameters:
    ///   - content: SSH 配置文件的文本内容
    ///   - overwriteExisting: 是否覆盖已存在的同名主机，默认 false
    /// - Returns: 导入结果统计
    /// - Throws: `SSHConfigParseError` 文本解析失败时抛出
    static func importConfig(
        content: String,
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        let entries = try SSHConfigParser.parse(content: content)
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    // MARK: - 私有辅助方法

    /// 批量导入配置条目
    ///
    /// 逐条处理导入逻辑，每个条目独立处理，单个失败不影响其他条目。
    ///
    /// 处理流程（每个条目）：
    /// 1. **通配符过滤**：跳过含 `*` 或 `?` 的 Host 别名
    /// 2. **重复检测**：查询数据库中是否已存在相同 hostname 的主机
    /// 3. **身份解析**：如果条目引用了 IdentityFile，尝试关联或创建 Identity
    /// 4. **模型转换**：将 SSHConfigEntry 转换为 Host 模型
    /// 5. **数据库保存**：通过 HostRepository 持久化到 SQLite
    ///
    /// - Parameters:
    ///   - entries: 解析后的配置条目数组
    ///   - overwriteExisting: 是否覆盖已存在的同名主机
    /// - Returns: 导入结果统计
    private static func importEntries(
        _ entries: [SSHConfigEntry],
        overwriteExisting: Bool
    ) async -> ImportResult {
        var imported = 0
        var skipped = 0
        var errors: [(String, String)] = []

        for entry in entries {
            do {
                // 跳过通配符主机（如 "web-*"、"test-?"）
                // 通配符主机是 SSH 的模式匹配规则，不是具体的主机配置
                if entry.host.contains("*") || entry.host.contains("?") {
                    skipped += 1
                    continue
                }

                // 重复检测：检查数据库中是否已存在相同 hostname 的主机
                if !overwriteExisting {
                    if try hostExists(hostname: entry.hostname ?? entry.host) {
                        skipped += 1
                        continue
                    }
                }

                // 解析 Identity：处理 IdentityFile 引用的私钥
                let identityId = try await resolveIdentity(from: entry)

                // 将配置条目转换为 Host 模型，并关联 Identity
                var host = entry.toHost()
                host.identityId = identityId

                // 保存到数据库
                try HostRepository.shared.save(host)

                imported += 1

            } catch {
                // 记录错误但不中断导入流程
                errors.append((entry.host, error.localizedDescription))
            }
        }

        return ImportResult(
            imported: imported,
            skipped: skipped,
            errors: errors
        )
    }

    /// 检查数据库中是否已存在指定 hostname 的主机
    ///
    /// 通过全量查询所有主机并遍历匹配来检测重复。
    /// 对于大量主机的场景可考虑优化为数据库层查询。
    ///
    /// - Parameter hostname: 要检查的主机名
    /// - Returns: true 表示已存在，false 表示不存在
    /// - Throws: 数据库查询失败时抛出
    private static func hostExists(hostname: String) throws -> Bool {
        let hosts = try HostRepository.shared.getAll()
        return hosts.contains { $0.hostname == hostname }
    }

    /// 解析配置条目中的 Identity（SSH 私钥身份）
    ///
    /// 处理流程：
    /// 1. 取配置中的第一个 IdentityFile 路径（SSH 使用第一个匹配的密钥）
    /// 2. 检查文件是否存在，不存在则跳过
    /// 3. 在已有 Identity 中查找是否已关联此密钥文件
    /// 4. 若已存在则直接返回其 ID
    /// 5. 若不存在则创建新的 Identity 记录
    ///
    /// 注意：由于 macOS 沙盒限制，无法在此自动创建安全域书签。
    /// 新创建的 Identity 的 keyPathBookmark 为 nil，
    /// 用户需要在使用时通过 NSOpenPanel 手动选择文件以授权访问。
    ///
    /// - Parameter entry: SSH 配置条目
    /// - Returns: 关联的 Identity ID，若无 IdentityFile 配置则返回 nil
    /// - Throws: 数据库操作失败时抛出
    private static func resolveIdentity(from entry: SSHConfigEntry) async throws -> UUID? {
        // 获取第一个 IdentityFile 路径（SSH 使用首个匹配）
        guard let keyPath = entry.identityFiles.first else {
            return nil
        }

        let keyURL = URL(fileURLWithPath: keyPath)

        // 检查私钥文件是否存在于文件系统中
        guard FileManager.default.fileExists(atPath: keyURL.path) else {
            // 文件不存在，跳过身份解析（不报错，允许后续手动配置）
            return nil
        }

        // 在已有的 keyfile 类型 Identity 中查找是否已关联此密钥
        let existingIdentities = try IdentityRepository.shared.getKeyfiles()

        for identity in existingIdentities {
            // 通过安全域书签解析路径，与目标路径比较
            if let bookmark = identity.keyPathBookmark,
               let existingPath = BookmarkManager.shared.filePath(from: bookmark),
               existingPath == keyPath {
                // 已存在匹配的 Identity，直接复用
                return identity.id
            }
            if identity.keyPathBookmark == nil,
               identity.keyDisplayName == keyURL.lastPathComponent {
                return identity.id
            }
        }

        // 未找到匹配的 Identity，需要创建新的
        // 注意：keyPathBookmark 设为 nil，因为沙盒环境下无法自动创建书签
        // 用户首次使用此 Identity 时需要通过文件选择面板手动授权
        let newIdentity = Identity(
            type: .keyfile,
            keyPathBookmark: nil,  // 需要用户后续通过 NSOpenPanel 手动选择文件
            keyDisplayName: keyURL.lastPathComponent,
            keychainRef: nil
        )

        try IdentityRepository.shared.save(newIdentity)

        return newIdentity.id
    }
}
