//
//  PromptDetector.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

/// Detects SSH prompts in terminal output
final class PromptDetector: Sendable {
    /// Types of prompts that can be detected
    enum PromptType: Equatable, Sendable {
        case password
        case passphrase(keyPath: String?)
        case hostKeyConfirm(fingerprint: String?)
        case hostKeyChanged
        case unprotectedPrivateKey(keyPath: String?)
        case connectionRefused
        case connectionTimeout
        case authenticationFailed
    }

    // MARK: - Pre-compiled Patterns

    /// Container for pre-compiled regex patterns (compiled once at app startup)
    private struct CompiledPatterns: Sendable {
        let passwordPatterns: [NSRegularExpression]
        let passphrasePatterns: [NSRegularExpression]
        let hostKeyPatterns: [NSRegularExpression]
        let unprotectedKeyPattern: NSRegularExpression?
        let fingerprintPattern: NSRegularExpression?

        init() {
            self.passwordPatterns = Self.compile([
                "[Pp]assword\\s*:",
                "[Pp]assword for .+:",
                "\\(.+\\)\\s*[Pp]assword\\s*:",
                ".+@.+'s password:"
            ])
            self.passphrasePatterns = Self.compile([
                "Enter passphrase for (?:key )?['\"]?(.+?)['\"]?\\s*:",
                "Enter passphrase for .+:"
            ])
            self.hostKeyPatterns = Self.compile([
                "Are you sure you want to continue connecting \\(yes/no(?:/\\[fingerprint\\])?\\)\\?",
                "Are you sure you want to continue connecting\\?"
            ])
            self.unprotectedKeyPattern = try? NSRegularExpression(
                pattern: "Permissions [0-9]+ for ['\"]?(.+?)['\"]? are too open",
                options: []
            )
            self.fingerprintPattern = try? NSRegularExpression(
                pattern: "(?:ED25519|RSA|ECDSA|DSA) key fingerprint is ([A-Za-z0-9:+/=]+)",
                options: []
            )
        }

        private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
            patterns.compactMap { try? NSRegularExpression(pattern: $0, options: []) }
        }
    }

    /// Pre-compiled patterns (single static instance, thread-safe)
    private static let compiled = CompiledPatterns()

    // MARK: - Plain String Patterns (no regex needed)

    /// Host key changed patterns (plain string matching)
    private static let hostKeyChangedPatterns: [String] = [
        "@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@",
        "REMOTE HOST IDENTIFICATION HAS CHANGED",
        "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED"
    ]

    /// Error patterns (plain string matching)
    private static let connectionRefusedPattern = "Connection refused"
    private static let connectionTimeoutPattern = "Connection timed out"
    private static let authFailedPatterns = [
        "Permission denied",
        "Authentication failed"
    ]

    // MARK: - State

    /// Buffer for accumulating output
    private let bufferLock = NSLock()
    private var _buffer: String = ""

    private var buffer: String {
        get {
            bufferLock.lock()
            defer { bufferLock.unlock() }
            return _buffer
        }
        set {
            bufferLock.lock()
            defer { bufferLock.unlock() }
            _buffer = newValue
        }
    }

    /// Maximum buffer size (2KB)
    private let maxBufferSize = 2048

    // MARK: - Public Methods

    /// Feed data to the detector
    /// - Parameter data: Output data from SSH
    /// - Returns: Detected prompt type, if any
    func feed(_ data: Data) -> PromptType? {
        guard let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return feed(text)
    }

    /// Feed text to the detector
    /// - Parameter text: Output text from SSH
    /// - Returns: Detected prompt type, if any
    func feed(_ text: String) -> PromptType? {
        // Append to buffer
        bufferLock.lock()
        _buffer += text
        // Trim buffer if too large
        if _buffer.count > maxBufferSize {
            _buffer = String(_buffer.suffix(maxBufferSize))
        }
        let currentBuffer = _buffer
        bufferLock.unlock()

        return detect(in: currentBuffer)
    }

    /// Clear the buffer
    func clear() {
        buffer = ""
    }

    // MARK: - Private Methods

    private func detect(in text: String) -> PromptType? {
        // Check for host key changed (highest priority - security issue)
        for pattern in Self.hostKeyChangedPatterns {
            if text.contains(pattern) {
                return .hostKeyChanged
            }
        }

        // Check for unprotected private key file
        if text.contains("UNPROTECTED PRIVATE KEY FILE") {
            if let match = firstMatch(regex: Self.compiled.unprotectedKeyPattern, in: text),
               match.count > 1 {
                return .unprotectedPrivateKey(keyPath: match[1])
            }
            return .unprotectedPrivateKey(keyPath: nil)
        }

        // Check for host key confirmation
        for regex in Self.compiled.hostKeyPatterns {
            if matches(regex: regex, in: text) {
                let fingerprint = extractFingerprint(from: text)
                return .hostKeyConfirm(fingerprint: fingerprint)
            }
        }

        // Check for passphrase prompt
        for regex in Self.compiled.passphrasePatterns {
            if let match = firstMatch(regex: regex, in: text) {
                let keyPath = match.count > 1 ? match[1] : nil
                return .passphrase(keyPath: keyPath)
            }
        }

        // Check for password prompt
        for regex in Self.compiled.passwordPatterns {
            if matches(regex: regex, in: text) {
                return .password
            }
        }

        // Check for errors
        if text.contains(Self.connectionRefusedPattern) {
            return .connectionRefused
        }

        if text.contains(Self.connectionTimeoutPattern) {
            return .connectionTimeout
        }

        for pattern in Self.authFailedPatterns {
            if text.contains(pattern) {
                return .authenticationFailed
            }
        }

        return nil
    }

    /// Check if pre-compiled regex matches text
    private func matches(regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    /// Get first match with capture groups using pre-compiled regex
    private func firstMatch(regex: NSRegularExpression?, in text: String) -> [String]? {
        guard let regex = regex else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else {
            return nil
        }

        var results: [String] = []
        for i in 0..<match.numberOfRanges {
            if let range = Range(match.range(at: i), in: text) {
                results.append(String(text[range]))
            } else {
                results.append("")
            }
        }
        return results
    }

    private func extractFingerprint(from text: String) -> String? {
        guard let match = firstMatch(regex: Self.compiled.fingerprintPattern, in: text),
              match.count > 1 else {
            return nil
        }
        return match[1]
    }
}
