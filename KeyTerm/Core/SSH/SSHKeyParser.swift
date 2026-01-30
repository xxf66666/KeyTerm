//
//  SSHKeyParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Parsed information about an SSH key file
struct SSHKeyInfo: Sendable {
    let keyType: String       // e.g., "RSA", "Ed25519", "ECDSA"
    let format: String        // e.g., "OpenSSH", "PEM (PKCS#1)"
    let fileSize: Int64
    let modificationDate: Date?
    let isEncrypted: Bool
}

/// Parses SSH private key files to extract metadata
enum SSHKeyParser {

    /// Parse key info from a security-scoped bookmark
    static func parse(bookmark: Data) -> SSHKeyInfo? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                parseFile(at: url)
            }
        } catch {
            return nil
        }
    }

    /// Parse key info from a file URL (must already have access)
    static func parseFile(at url: URL) -> SSHKeyInfo? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }

        guard let header = String(data: data.prefix(2048), encoding: .utf8) else {
            return nil
        }

        let format = detectFormat(header)
        let keyType = detectKeyType(header, data: data)
        let isEncrypted = detectEncryption(header)

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? Int64) ?? Int64(data.count)
        let modDate = attrs?[.modificationDate] as? Date

        return SSHKeyInfo(
            keyType: keyType,
            format: format,
            fileSize: fileSize,
            modificationDate: modDate,
            isEncrypted: isEncrypted
        )
    }

    // MARK: - Format Detection

    private static func detectFormat(_ header: String) -> String {
        if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            return "OpenSSH"
        } else if header.contains("BEGIN RSA PRIVATE KEY") {
            return "PEM (PKCS#1)"
        } else if header.contains("BEGIN EC PRIVATE KEY") {
            return "PEM (SEC1)"
        } else if header.contains("BEGIN DSA PRIVATE KEY") {
            return "PEM (DSA)"
        } else if header.contains("BEGIN ENCRYPTED PRIVATE KEY") {
            return "PEM (PKCS#8 Encrypted)"
        } else if header.contains("BEGIN PRIVATE KEY") {
            return "PEM (PKCS#8)"
        } else {
            return "Unknown"
        }
    }

    // MARK: - Key Type Detection

    private static func detectKeyType(_ header: String, data: Data) -> String {
        // PEM formats embed the key type in the header
        if header.contains("BEGIN RSA PRIVATE KEY") {
            return "RSA"
        } else if header.contains("BEGIN EC PRIVATE KEY") {
            return "ECDSA"
        } else if header.contains("BEGIN DSA PRIVATE KEY") {
            return "DSA"
        } else if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            // OpenSSH format encodes key type in the binary payload
            return parseOpenSSHKeyType(from: header) ?? "Unknown"
        } else {
            return "Unknown"
        }
    }

    private static func parseOpenSSHKeyType(from content: String) -> String? {
        // Extract base64-encoded body (skip header/footer lines)
        let lines = content.components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }

        let base64String = lines.joined()
        guard let data = Data(base64Encoded: base64String) else {
            return nil
        }

        // Search for known key type strings in the binary data
        let keyTypes: [(pattern: [UInt8], name: String)] = [
            (Array("ssh-ed25519".utf8), "Ed25519"),
            (Array("ssh-rsa".utf8), "RSA"),
            (Array("ecdsa-sha2-nistp256".utf8), "ECDSA (P-256)"),
            (Array("ecdsa-sha2-nistp384".utf8), "ECDSA (P-384)"),
            (Array("ecdsa-sha2-nistp521".utf8), "ECDSA (P-521)"),
            (Array("ssh-dss".utf8), "DSA"),
            (Array("sk-ssh-ed25519".utf8), "Ed25519-SK"),
            (Array("sk-ecdsa-sha2-nistp256".utf8), "ECDSA-SK"),
        ]

        let bytes = [UInt8](data)
        for (pattern, name) in keyTypes {
            if containsSubsequence(bytes, pattern) {
                return name
            }
        }

        return nil
    }

    // MARK: - Encryption Detection

    private static func detectEncryption(_ header: String) -> Bool {
        // PEM encrypted keys
        if header.contains("ENCRYPTED") || header.contains("Proc-Type: 4,ENCRYPTED") {
            return true
        }
        // OpenSSH format: check for bcrypt/aes encryption markers
        if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            // OpenSSH keys with passphrase use aes256-ctr or similar
            // The cipher name appears in the binary data after the magic
            // For a quick check, unencrypted keys contain "none" as cipher
            let lines = header.components(separatedBy: .newlines)
                .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            let base64String = lines.joined()
            if let data = Data(base64Encoded: base64String) {
                let bytes = [UInt8](data)
                let nonePattern = Array("none".utf8)
                // In unencrypted OpenSSH keys, "none" appears as the cipher name
                // If we find "none" near the beginning, it's likely unencrypted
                let searchRange = bytes.prefix(min(bytes.count, 64))
                if !containsSubsequence(Array(searchRange), nonePattern) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Helpers

    private static func containsSubsequence(_ array: [UInt8], _ sub: [UInt8]) -> Bool {
        guard sub.count <= array.count else { return false }
        for i in 0...(array.count - sub.count) {
            if Array(array[i..<(i + sub.count)]) == sub {
                return true
            }
        }
        return false
    }

    // MARK: - Key Content Reading

    /// Read the full private key file content (PEM text)
    static func readKeyContent(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                try String(contentsOf: url, encoding: .utf8)
            }
        } catch {
            return nil
        }
    }

    /// Derive public key from private key using ssh-keygen -y
    /// Returns nil if the key is encrypted (passphrase-protected) or inaccessible
    static func derivePublicKey(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
                process.arguments = ["-y", "-f", url.path]

                let outputPipe = Pipe()
                process.standardOutput = outputPipe
                process.standardError = Pipe()
                // /dev/null prevents passphrase prompt from blocking
                process.standardInput = FileHandle.nullDevice

                try process.run()
                process.waitUntilExit()

                guard process.terminationStatus == 0 else { return nil }

                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (result?.isEmpty == true) ? nil : result
            }
        } catch {
            return nil
        }
    }

    /// Get the key fingerprint using ssh-keygen -l
    static func fingerprint(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
                process.arguments = ["-l", "-f", url.path]

                let outputPipe = Pipe()
                process.standardOutput = outputPipe
                process.standardError = Pipe()
                process.standardInput = FileHandle.nullDevice

                try process.run()
                process.waitUntilExit()

                guard process.terminationStatus == 0 else { return nil }

                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (result?.isEmpty == true) ? nil : result
            }
        } catch {
            return nil
        }
    }

    /// Format file size to human-readable string
    static func formatFileSize(_ bytes: Int64) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        } else if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
        }
    }
}
