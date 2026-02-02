//
//  BookmarkManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// =============================================================================
// 模块说明：安全作用域书签管理器
//
// 在 macOS 沙盒环境中，应用无法直接访问用户文件系统中的任意文件。
// 当用户通过 NSOpenPanel 选择文件后，系统会授予临时访问权限，
// 但应用重启后该权限即失效。安全作用域书签（Security-Scoped Bookmark）
// 机制允许应用将访问权限持久化存储，在后续启动时恢复对该文件的访问。
//
// BookmarkManager 封装了书签的完整生命周期：
//   1. 创建书签（createBookmark）：将用户选择的文件 URL 序列化为 Data
//   2. 解析书签（resolveBookmark）：将 Data 反序列化为可访问的 URL
//   3. 访问管理（startAccessing/stopAccessing）：管理安全作用域资源的访问权限
//   4. 便捷访问（withAccess）：RAII 风格的安全访问封装
//   5. 验证书签（validateBookmark）：检查书签是否仍然有效
//
// 引用计数机制说明：
//   macOS 的 startAccessingSecurityScopedResource() 和
//   stopAccessingSecurityScopedResource() 必须成对调用。
//   如果同一个 URL 被多处代码同时访问（如 SSHSession 和 IdentityRepository），
//   过早调用 stop 会导致其他位置的访问失效。
//   BookmarkManager 内部维护了一个 accessedURLs 字典（URL -> 访问计数），
//   只在首次访问时调用 start，在最后一次释放时调用 stop，
//   从而安全地支持嵌套/重入式访问。
//
// 线程安全：通过 NSLock 保护 accessedURLs 字典，支持多线程并发访问。
// 关联类型：IdentityRepository, PrivateKeyStore, SSHSession
// =============================================================================

import Foundation

/// 书签操作相关的错误类型
enum BookmarkError: Error, LocalizedError {
    /// 创建书签失败，包含底层系统错误
    case creationFailed(Error)
    /// 解析书签失败，包含底层系统错误
    case resolutionFailed(Error)
    /// 书签数据无效（格式损坏或不可识别）
    case invalidBookmark
    /// 文件访问被拒绝（安全作用域权限不足）
    case accessDenied
    /// 书签已过期（文件被移动、重命名或删除后书签失效）
    case bookmarkStale

    /// 本地化的错误描述信息
    var errorDescription: String? {
        switch self {
        case .creationFailed(let error):
            return "Failed to create bookmark: \(error.localizedDescription)"
        case .resolutionFailed(let error):
            return "Failed to resolve bookmark: \(error.localizedDescription)"
        case .invalidBookmark:
            return "The bookmark data is invalid"
        case .accessDenied:
            return "Access to the file was denied"
        case .bookmarkStale:
            return "The bookmark is stale and needs to be recreated"
        }
    }
}

/// 安全作用域书签管理器，负责在沙盒环境下持久化和恢复文件访问权限。
///
/// 采用单例模式，通过引用计数机制安全管理资源的访问生命周期，
/// 支持嵌套/重入式访问同一个文件 URL。
///
/// 标记为 `Sendable` 表示可在并发上下文中安全使用（内部通过 NSLock 保护状态）。
final class BookmarkManager: Sendable {
    /// 全局唯一实例
    static let shared = BookmarkManager()

    /// 保护 accessedURLs 字典的互斥锁，确保线程安全
    private let accessLock = NSLock()

    /// 当前正在访问的 URL 及其引用计数（URL -> 访问次数）。
    /// 只有当引用计数从 0 变为 1 时才调用系统的 startAccessingSecurityScopedResource()，
    /// 从 1 变为 0 时才调用 stopAccessingSecurityScopedResource()。
    private var accessedURLs: [URL: Int] = [:]

    private init() {}

    // MARK: - 书签创建

    /// 为指定 URL 创建安全作用域书签。
    ///
    /// 生成的书签数据（Data）可持久化存储到数据库中，
    /// 后续通过 `resolveBookmark(_:)` 恢复对该文件的访问权限。
    ///
    /// - Parameter url: 要创建书签的文件 URL（必须是用户通过 NSOpenPanel 显式选择的文件）
    /// - Returns: 可持久化存储的书签数据
    /// - Throws: `BookmarkError.creationFailed` 创建失败时抛出
    func createBookmark(for url: URL) throws -> Data {
        do {
            let bookmark = try url.bookmarkData(
                // withSecurityScope: 创建安全作用域书签，支持沙盒外文件访问
                // securityScopeAllowOnlyReadAccess: 仅授予只读权限，保障安全性
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            return bookmark
        } catch {
            throw BookmarkError.creationFailed(error)
        }
    }

    // MARK: - 书签解析

    /// 将安全作用域书签数据解析为文件 URL。
    ///
    /// 解析后的 URL 需要通过 `startAccessing(_:)` 激活访问权限后才能读取文件内容。
    ///
    /// - Parameter bookmark: 之前通过 `createBookmark(for:)` 创建的书签数据
    /// - Returns: 解析出的文件 URL
    /// - Throws: `BookmarkError.bookmarkStale` 书签过期时抛出；
    ///           `BookmarkError.resolutionFailed` 解析失败时抛出
    func resolveBookmark(_ bookmark: Data) throws -> URL {
        var isStale = false

        do {
            let url = try URL(
                resolvingBookmarkData: bookmark,
                // withSecurityScope: 解析为安全作用域 URL
                // withoutUI: 不弹出系统对话框（静默解析）
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

            // 检查书签是否过期（文件被移动/重命名后书签会变为 stale）
            if isStale {
                throw BookmarkError.bookmarkStale
            }

            return url
        } catch {
            if isStale {
                throw BookmarkError.bookmarkStale
            } else {
                throw BookmarkError.resolutionFailed(error)
            }
        }
    }

    // MARK: - 访问权限管理

    /// 开始访问安全作用域资源（引用计数 +1）。
    ///
    /// 内部维护引用计数：仅在首次访问（计数 0->1）时调用系统的
    /// `startAccessingSecurityScopedResource()`，后续重复调用仅递增计数。
    /// 这样可以安全支持多处代码同时访问同一个文件。
    ///
    /// - Parameter url: 要访问的 URL（必须是通过 `resolveBookmark` 获取的安全作用域 URL）
    /// - Returns: 访问是否成功授权
    @discardableResult
    func startAccessing(_ url: URL) -> Bool {
        accessLock.lock()
        defer { accessLock.unlock() }

        // 获取当前引用计数
        let currentCount = accessedURLs[url] ?? 0

        // 仅在首次访问时调用系统 API 获取访问权限
        if currentCount == 0 {
            guard url.startAccessingSecurityScopedResource() else {
                return false
            }
        }

        // 递增引用计数
        accessedURLs[url] = currentCount + 1
        return true
    }

    /// 停止访问安全作用域资源（引用计数 -1）。
    ///
    /// 内部维护引用计数：仅在最后一次释放（计数 1->0）时调用系统的
    /// `stopAccessingSecurityScopedResource()`，避免提前释放导致其他访问者失效。
    ///
    /// - Parameter url: 要停止访问的 URL
    func stopAccessing(_ url: URL) {
        accessLock.lock()
        defer { accessLock.unlock() }

        guard let currentCount = accessedURLs[url], currentCount > 0 else {
            return
        }

        let newCount = currentCount - 1

        if newCount == 0 {
            // 引用计数归零，释放系统级访问权限并移除记录
            url.stopAccessingSecurityScopedResource()
            accessedURLs.removeValue(forKey: url)
        } else {
            // 还有其他访问者，仅递减计数
            accessedURLs[url] = newCount
        }
    }

    /// 在安全作用域访问保护下执行闭包（RAII 风格）。
    ///
    /// 自动处理书签解析、访问权限获取和释放，确保资源不会泄漏。
    /// 闭包执行完毕或抛出异常后，访问权限都会被正确释放。
    ///
    /// - Parameter bookmark: 要访问的文件书签数据
    /// - Parameter block: 在获得访问权限后执行的闭包，接收解析出的文件 URL
    /// - Returns: 闭包的返回值
    /// - Throws: `BookmarkError` 或闭包内部抛出的错误
    func withAccess<T>(to bookmark: Data, _ block: (URL) throws -> T) throws -> T {
        let url = try resolveBookmark(bookmark)

        guard startAccessing(url) else {
            throw BookmarkError.accessDenied
        }

        // defer 确保无论闭包成功还是异常，都会释放访问权限
        defer { stopAccessing(url) }

        return try block(url)
    }

    // MARK: - 书签验证

    /// 验证书签是否仍然有效（文件存在且可访问）。
    ///
    /// 验证步骤：
    /// 1. 解析书签为 URL
    /// 2. 检查文件是否存在于磁盘
    /// 3. 尝试获取访问权限
    /// 4. 尝试读取文件属性（验证实际可读性）
    ///
    /// - Parameter bookmark: 要验证的书签数据
    /// - Returns: 书签有效返回 true，任何步骤失败返回 false
    func validateBookmark(_ bookmark: Data) -> Bool {
        do {
            let url = try resolveBookmark(bookmark)

            // 检查文件是否存在
            guard FileManager.default.fileExists(atPath: url.path) else {
                return false
            }

            // 尝试获取访问权限
            guard startAccessing(url) else {
                return false
            }

            defer { stopAccessing(url) }

            // 尝试读取文件属性，验证实际可读性
            _ = try FileManager.default.attributesOfItem(atPath: url.path)

            return true
        } catch {
            return false
        }
    }

    /// 从书签数据中提取文件名（不需要访问权限）。
    ///
    /// - Parameter bookmark: 书签数据
    /// - Returns: 文件名（如 "id_rsa"），解析失败返回 nil
    func fileName(from bookmark: Data) -> String? {
        do {
            let url = try resolveBookmark(bookmark)
            return url.lastPathComponent
        } catch {
            return nil
        }
    }

    /// 从书签数据中提取完整文件路径（不需要访问权限）。
    ///
    /// - Parameter bookmark: 书签数据
    /// - Returns: 完整文件路径（如 "/Users/xxx/.ssh/id_rsa"），解析失败返回 nil
    func filePath(from bookmark: Data) -> String? {
        do {
            let url = try resolveBookmark(bookmark)
            return url.path
        } catch {
            return nil
        }
    }
}
