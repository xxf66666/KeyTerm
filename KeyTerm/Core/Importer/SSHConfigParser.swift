//
//  SSHConfigParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import Foundation

/// Represents a parsed SSH config host entry
struct SSHConfigEntry: Sendable {
    var host: String              // Host pattern (e.g., "myserver", "web-*")
    var hostname: String?         // Actual hostname
    var user: String?             // Username
    var port: Int?                // Port number
    var identityFiles: [String]   // Paths to identity files
    var proxyJump: String?        // ProxyJump configuration
    var proxyCommand: String?     // ProxyCommand (alternative to ProxyJump)
    var extraOptions: [String: String]  // Other SSH options

    /// Convert to Host model
    func toHost() -> Host {
        Host(
            alias: host,
            hostname: hostname ?? host,
            user: user,
            port: port ?? 22,
            groupId: nil,
            tags: [],
            notes: nil,
            isFavorite: false,
            proxyJump: proxyJump,
            identityId: nil, // Will be resolved separately
            extraOptions: extraOptions.isEmpty ? nil : encodeExtraOptions(),
            createdAt: Date(),
            updatedAt: Date(),
            lastConnectedAt: nil,
            lastStatus: nil
        )
    }

    private func encodeExtraOptions() -> String? {
        guard !extraOptions.isEmpty else { return nil }
        let jsonData = try? JSONSerialization.data(withJSONObject: extraOptions)
        return jsonData.flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// SSH Config parsing errors
enum SSHConfigParseError: Error, LocalizedError {
    case fileNotFound
    case invalidFormat(line: Int, reason: String)
    case readError(Error)

    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "SSH config file not found"
        case .invalidFormat(let line, let reason):
            return "Invalid format at line \(line): \(reason)"
        case .readError(let error):
            return "Failed to read file: \(error.localizedDescription)"
        }
    }
}

/// Parser for SSH config files
final class SSHConfigParser: Sendable {

    // MARK: - Public API

    /// Parse SSH config file at the given URL
    /// - Parameter fileURL: URL to the SSH config file
    /// - Returns: Array of parsed host entries
    /// - Throws: SSHConfigParseError if parsing fails
    static func parse(fileURL: URL) throws -> [SSHConfigEntry] {
        // Check if file exists
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw SSHConfigParseError.fileNotFound
        }

        // Read file content
        let content: String
        do {
            content = try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            throw SSHConfigParseError.readError(error)
        }

        return try parse(content: content)
    }

    /// Parse SSH config from string content
    /// - Parameter content: The config file content
    /// - Returns: Array of parsed host entries
    /// - Throws: SSHConfigParseError if parsing fails
    static func parse(content: String) throws -> [SSHConfigEntry] {
        var entries: [SSHConfigEntry] = []
        var currentHost: String?
        var currentOptions: [String: Any] = [:]
        var lineNumber = 0

        let lines = content.components(separatedBy: .newlines)

        for line in lines {
            lineNumber += 1

            // Skip empty lines and comments
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            // Parse line into key-value
            guard let (key, value) = parseLine(trimmed, lineNumber: lineNumber) else {
                continue
            }

            // Handle Host directive (starts a new block)
            if key == "Host" {
                // Save previous host if exists
                if let host = currentHost {
                    let entry = createEntry(host: host, options: currentOptions)
                    entries.append(entry)
                }

                // Start new host
                currentHost = value
                currentOptions = [:]
            } else {
                // Accumulate options for current host
                if currentHost != nil {
                    accumulateOption(key: key, value: value, into: &currentOptions)
                }
            }
        }

        // Don't forget the last host
        if let host = currentHost {
            let entry = createEntry(host: host, options: currentOptions)
            entries.append(entry)
        }

        return entries
    }

    /// Parse the default SSH config location (~/.ssh/config)
    /// - Returns: Array of parsed host entries
    /// - Throws: SSHConfigParseError if parsing fails
    static func parseDefault() throws -> [SSHConfigEntry] {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let configURL = homeURL.appendingPathComponent(".ssh/config")
        return try parse(fileURL: configURL)
    }

    // MARK: - Private Helpers

    /// Parse a single line into key-value pair
    private static func parseLine(_ line: String, lineNumber: Int) -> (String, String)? {
        // Split by whitespace
        let components = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)

        guard components.count >= 2 else {
            // Single keyword without value (invalid for our purposes)
            return nil
        }

        let key = String(components[0])
        let value = String(components[1]).trimmingCharacters(in: .whitespaces)

        return (key, value)
    }

    /// Accumulate an option into the options dictionary
    private static func accumulateOption(key: String, value: String, into options: inout [String: Any]) {
        // Some options can appear multiple times (like IdentityFile)
        if key == "IdentityFile" {
            var identities = options["IdentityFile"] as? [String] ?? []
            identities.append(expandPath(value))
            options["IdentityFile"] = identities
        } else {
            // Most options appear once
            options[key] = value
        }
    }

    /// Create an SSHConfigEntry from accumulated options
    private static func createEntry(host: String, options: [String: Any]) -> SSHConfigEntry {
        var entry = SSHConfigEntry(
            host: host,
            hostname: nil,
            user: nil,
            port: nil,
            identityFiles: [],
            proxyJump: nil,
            proxyCommand: nil,
            extraOptions: [:]
        )

        for (key, value) in options {
            switch key {
            case "HostName":
                entry.hostname = value as? String

            case "User":
                entry.user = value as? String

            case "Port":
                if let portStr = value as? String, let port = Int(portStr) {
                    entry.port = port
                }

            case "IdentityFile":
                if let files = value as? [String] {
                    entry.identityFiles = files
                }

            case "ProxyJump":
                entry.proxyJump = value as? String

            case "ProxyCommand":
                entry.proxyCommand = value as? String

            default:
                // Store other options as extra
                if let strValue = value as? String {
                    entry.extraOptions[key] = strValue
                }
            }
        }

        return entry
    }

    /// Expand tilde (~) in paths
    private static func expandPath(_ path: String) -> String {
        if path.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            return path.replacingOccurrences(of: "~", with: home)
        }
        return path
    }
}
