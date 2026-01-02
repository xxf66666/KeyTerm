//
//  SSHConfigImporter.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import Foundation

/// Result of importing SSH config
struct ImportResult: Sendable {
    var imported: Int
    var skipped: Int
    var errors: [(String, String)]  // (host, error message)

    var total: Int {
        imported + skipped + errors.count
    }

    var hasErrors: Bool {
        !errors.isEmpty
    }
}

/// Imports SSH config entries into the database
final class SSHConfigImporter: Sendable {

    // MARK: - Public API

    /// Import SSH config from a file URL
    /// - Parameters:
    ///   - url: URL to the SSH config file
    ///   - overwriteExisting: Whether to overwrite hosts with the same hostname
    /// - Returns: Import result summary
    static func importConfig(
        from url: URL,
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        // Parse the config file
        let entries = try SSHConfigParser.parse(fileURL: url)

        // Import each entry
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    /// Import the default SSH config (~/.ssh/config)
    /// - Parameter overwriteExisting: Whether to overwrite hosts with the same hostname
    /// - Returns: Import result summary
    static func importDefaultConfig(
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        let entries = try SSHConfigParser.parseDefault()
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    /// Import from config content string
    /// - Parameters:
    ///   - content: The SSH config file content
    ///   - overwriteExisting: Whether to overwrite hosts with the same hostname
    /// - Returns: Import result summary
    static func importConfig(
        content: String,
        overwriteExisting: Bool = false
    ) async throws -> ImportResult {
        let entries = try SSHConfigParser.parse(content: content)
        return await importEntries(entries, overwriteExisting: overwriteExisting)
    }

    // MARK: - Private Helpers

    /// Import a batch of entries
    private static func importEntries(
        _ entries: [SSHConfigEntry],
        overwriteExisting: Bool
    ) async -> ImportResult {
        var imported = 0
        var skipped = 0
        var errors: [(String, String)] = []

        for entry in entries {
            do {
                // Skip wildcard hosts (e.g., "web-*")
                if entry.host.contains("*") || entry.host.contains("?") {
                    skipped += 1
                    continue
                }

                // Check if host already exists
                if !overwriteExisting {
                    if try hostExists(hostname: entry.hostname ?? entry.host) {
                        skipped += 1
                        continue
                    }
                }

                // Resolve identity if needed
                let identityId = try await resolveIdentity(from: entry)

                // Convert to Host model
                var host = entry.toHost()
                host.identityId = identityId

                // Save to database
                try HostRepository.shared.save(host)

                imported += 1

            } catch {
                errors.append((entry.host, error.localizedDescription))
            }
        }

        return ImportResult(
            imported: imported,
            skipped: skipped,
            errors: errors
        )
    }

    /// Check if a host with the given hostname already exists
    private static func hostExists(hostname: String) throws -> Bool {
        let hosts = try HostRepository.shared.getAll()
        return hosts.contains { $0.hostname == hostname }
    }

    /// Resolve identity from SSH config entry
    /// - Parameter entry: The config entry
    /// - Returns: Identity ID if resolved, nil otherwise
    private static func resolveIdentity(from entry: SSHConfigEntry) async throws -> UUID? {
        // Get the first identity file (SSH uses first match)
        guard let keyPath = entry.identityFiles.first else {
            return nil
        }

        let keyURL = URL(fileURLWithPath: keyPath)

        // Check if file exists
        guard FileManager.default.fileExists(atPath: keyURL.path) else {
            // File doesn't exist, skip identity
            return nil
        }

        // Check if we already have an identity for this key
        let existingIdentities = try IdentityRepository.shared.getKeyfiles()

        for identity in existingIdentities {
            if let bookmark = identity.keyPathBookmark,
               let existingPath = BookmarkManager.shared.filePath(from: bookmark),
               existingPath == keyPath {
                // Already have this identity
                return identity.id
            }
        }

        // Need to create a new identity
        // Note: We can't create a bookmark without user selection
        // So we'll just store the path as a reference for now
        // The user will need to re-select the file when they use it

        let newIdentity = Identity(
            type: .keyfile,
            keyPathBookmark: nil,  // Will be set when user selects file
            keyDisplayName: keyURL.lastPathComponent,
            keychainRef: nil
        )

        try IdentityRepository.shared.save(newIdentity)

        return newIdentity.id
    }
}
