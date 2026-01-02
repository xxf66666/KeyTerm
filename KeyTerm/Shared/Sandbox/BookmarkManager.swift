//
//  BookmarkManager.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import Foundation

/// Errors that can occur when working with bookmarks
enum BookmarkError: Error, LocalizedError {
    case creationFailed(Error)
    case resolutionFailed(Error)
    case invalidBookmark
    case accessDenied
    case bookmarkStale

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

/// Manages security-scoped bookmarks for sandboxed file access
final class BookmarkManager: Sendable {
    static let shared = BookmarkManager()

    /// Active access tracking
    private let accessLock = NSLock()
    private var accessedURLs: [URL: Int] = [:] // URL -> access count

    private init() {}

    // MARK: - Bookmark Creation

    /// Creates a security-scoped bookmark for the given URL
    /// - Parameter url: The URL to create a bookmark for (must be user-selected)
    /// - Returns: Bookmark data that can be stored
    /// - Throws: BookmarkError if creation fails
    func createBookmark(for url: URL) throws -> Data {
        do {
            let bookmark = try url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            return bookmark
        } catch {
            throw BookmarkError.creationFailed(error)
        }
    }

    // MARK: - Bookmark Resolution

    /// Resolves a security-scoped bookmark to a URL
    /// - Parameter bookmark: The bookmark data to resolve
    /// - Returns: The resolved URL
    /// - Throws: BookmarkError if resolution fails
    func resolveBookmark(_ bookmark: Data) throws -> URL {
        var isStale = false

        do {
            let url = try URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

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

    // MARK: - Access Management

    /// Starts accessing the security-scoped resource
    /// - Parameter url: The URL to start accessing (must be from resolveBookmark)
    /// - Returns: true if access was granted, false otherwise
    @discardableResult
    func startAccessing(_ url: URL) -> Bool {
        accessLock.lock()
        defer { accessLock.unlock() }

        // Increment access count
        let currentCount = accessedURLs[url] ?? 0

        // Only call startAccessingSecurityScopedResource for the first access
        if currentCount == 0 {
            guard url.startAccessingSecurityScopedResource() else {
                return false
            }
        }

        accessedURLs[url] = currentCount + 1
        return true
    }

    /// Stops accessing the security-scoped resource
    /// - Parameter url: The URL to stop accessing
    func stopAccessing(_ url: URL) {
        accessLock.lock()
        defer { accessLock.unlock() }

        guard let currentCount = accessedURLs[url], currentCount > 0 else {
            return
        }

        let newCount = currentCount - 1

        if newCount == 0 {
            url.stopAccessingSecurityScopedResource()
            accessedURLs.removeValue(forKey: url)
        } else {
            accessedURLs[url] = newCount
        }
    }

    /// Executes a block with security-scoped access to the URL
    /// - Parameters:
    ///   - bookmark: The bookmark to resolve and access
    ///   - block: The block to execute with access
    /// - Returns: The result of the block
    /// - Throws: BookmarkError or errors from the block
    func withAccess<T>(to bookmark: Data, _ block: (URL) throws -> T) throws -> T {
        let url = try resolveBookmark(bookmark)

        guard startAccessing(url) else {
            throw BookmarkError.accessDenied
        }

        defer { stopAccessing(url) }

        return try block(url)
    }

    // MARK: - Validation

    /// Validates whether a bookmark is still valid
    /// - Parameter bookmark: The bookmark to validate
    /// - Returns: true if valid, false otherwise
    func validateBookmark(_ bookmark: Data) -> Bool {
        do {
            let url = try resolveBookmark(bookmark)

            // Check if file exists
            guard FileManager.default.fileExists(atPath: url.path) else {
                return false
            }

            // Try to access it
            guard startAccessing(url) else {
                return false
            }

            defer { stopAccessing(url) }

            // Try to read file attributes as a validation
            _ = try FileManager.default.attributesOfItem(atPath: url.path)

            return true
        } catch {
            return false
        }
    }

    /// Gets the file name from a bookmark without requiring access
    /// - Parameter bookmark: The bookmark data
    /// - Returns: The file name, or nil if it cannot be determined
    func fileName(from bookmark: Data) -> String? {
        do {
            let url = try resolveBookmark(bookmark)
            return url.lastPathComponent
        } catch {
            return nil
        }
    }

    /// Gets the full path from a bookmark without requiring access
    /// - Parameter bookmark: The bookmark data
    /// - Returns: The file path, or nil if it cannot be determined
    func filePath(from bookmark: Data) -> String? {
        do {
            let url = try resolveBookmark(bookmark)
            return url.path
        } catch {
            return nil
        }
    }
}
