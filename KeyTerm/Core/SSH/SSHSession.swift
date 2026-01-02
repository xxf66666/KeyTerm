//
//  SSHSession.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation
import SwiftUI

/// SSH session state
enum SSHSessionState: Equatable, Sendable {
    case disconnected
    case connecting
    case waitingForPassword
    case waitingForPassphrase(keyPath: String?)
    case waitingForHostKeyConfirm(fingerprint: String?)
    case connected
    case disconnecting
    case failed(SSHSessionError)
}

/// SSH session errors
enum SSHSessionError: Error, Equatable, Sendable {
    case connectionRefused
    case connectionTimeout
    case authenticationFailed
    case hostKeyChanged
    case processExitedUnexpectedly(code: Int32)
    case ptyError(String)

    var localizedDescription: String {
        switch self {
        case .connectionRefused:
            return "Connection refused"
        case .connectionTimeout:
            return "Connection timed out"
        case .authenticationFailed:
            return "Authentication failed"
        case .hostKeyChanged:
            return "Remote host identification has changed"
        case .processExitedUnexpectedly(let code):
            return "Process exited with code \(code)"
        case .ptyError(let message):
            return "PTY error: \(message)"
        }
    }
}

/// Manages an SSH connection session
@Observable
@MainActor
final class SSHSession {
    /// The host configuration
    let host: Host

    /// Current session state
    private(set) var state: SSHSessionState = .disconnected

    /// Session title (for tab display)
    var title: String

    /// PTY controller
    private var pty: PTYController?

    /// Prompt detector
    private let promptDetector = PromptDetector()

    /// Callback for terminal output data
    var onOutput: ((Data) -> Void)?

    /// Callback when state changes
    var onStateChange: ((SSHSessionState) -> Void)?

    /// Whether password is being remembered
    var rememberCredential = false

    init(host: Host) {
        self.host = host
        self.title = host.displayName
    }

    // MARK: - Connection

    /// Connect to the host
    func connect() {
        guard state == .disconnected || isFailedState else { return }

        state = .connecting
        onStateChange?(state)
        promptDetector.clear()

        // Resolve identity if needed
        var identity: Identity?
        if let identityId = host.identityId {
            identity = try? IdentityRepository.shared.get(id: identityId)
        }

        // Build SSH arguments
        let args = SSHCommandBuilder.buildArguments(for: host, identity: identity)

        // Create PTY
        let pty = PTYController()
        self.pty = pty

        // Set up callbacks
        pty.onDataReceived = { [weak self] data in
            Task { @MainActor in
                self?.handleOutput(data)
            }
        }

        pty.onProcessExit = { [weak self] exitCode in
            Task { @MainActor in
                self?.handleProcessExit(exitCode)
            }
        }

        // Start SSH process
        do {
            try pty.start(
                path: SSHCommandBuilder.sshPath,
                arguments: args
            )
        } catch {
            state = .failed(.ptyError(error.localizedDescription))
            onStateChange?(state)
        }
    }

    /// Disconnect from the host
    func disconnect() {
        guard state != .disconnected else { return }

        state = .disconnecting
        onStateChange?(state)

        pty?.stop()
        pty = nil

        state = .disconnected
        onStateChange?(state)
    }

    /// Reconnect to the host
    func reconnect() {
        disconnect()
        connect()
    }

    // MARK: - Input

    /// Write data to the terminal
    func write(_ data: Data) {
        pty?.write(data)
    }

    /// Write string to the terminal
    func write(_ string: String) {
        pty?.write(string)
    }

    /// Send password response
    func sendPassword(_ password: String) {
        guard state == .waitingForPassword else { return }

        // Save to keychain if requested
        if rememberCredential {
            try? KeychainManager.shared.savePassword(password, for: host)
        }

        // Send password followed by newline
        write(password + "\n")

        // Update state
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// Send passphrase response
    func sendPassphrase(_ passphrase: String, forKeyPath keyPath: String?) {
        guard case .waitingForPassphrase = state else { return }

        // Save to keychain if requested
        if rememberCredential, let path = keyPath {
            try? KeychainManager.shared.savePassphrase(passphrase, forKeyPath: path)
        }

        // Send passphrase followed by newline
        write(passphrase + "\n")

        // Update state
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// Send host key confirmation response
    func sendHostKeyResponse(accept: Bool) {
        guard case .waitingForHostKeyConfirm = state else { return }

        write(accept ? "yes\n" : "no\n")

        if accept {
            state = .connecting
        } else {
            disconnect()
        }
        onStateChange?(state)
        promptDetector.clear()
    }

    /// Resize terminal
    func resize(cols: UInt16, rows: UInt16) {
        pty?.setTerminalSize(cols: cols, rows: rows)
    }

    // MARK: - Private

    private var isFailedState: Bool {
        if case .failed = state {
            return true
        }
        return false
    }

    private func handleOutput(_ data: Data) {
        // Forward to terminal view
        onOutput?(data)

        // Check for prompts
        if let promptType = promptDetector.feed(data) {
            handlePrompt(promptType)
        }
    }

    private func handlePrompt(_ promptType: PromptDetector.PromptType) {
        switch promptType {
        case .password:
            // Try auto-fill from keychain
            if let savedPassword = KeychainManager.shared.getPassword(for: host) {
                write(savedPassword + "\n")
                promptDetector.clear()
            } else {
                state = .waitingForPassword
                onStateChange?(state)
            }

        case .passphrase(let keyPath):
            // Try auto-fill from keychain
            if let path = keyPath,
               let savedPassphrase = KeychainManager.shared.getPassphrase(forKeyPath: path) {
                write(savedPassphrase + "\n")
                promptDetector.clear()
            } else {
                state = .waitingForPassphrase(keyPath: keyPath)
                onStateChange?(state)
            }

        case .hostKeyConfirm(let fingerprint):
            state = .waitingForHostKeyConfirm(fingerprint: fingerprint)
            onStateChange?(state)

        case .hostKeyChanged:
            state = .failed(.hostKeyChanged)
            onStateChange?(state)
            disconnect()

        case .connectionRefused:
            state = .failed(.connectionRefused)
            onStateChange?(state)

        case .connectionTimeout:
            state = .failed(.connectionTimeout)
            onStateChange?(state)

        case .authenticationFailed:
            state = .failed(.authenticationFailed)
            onStateChange?(state)
        }
    }

    private func handleProcessExit(_ exitCode: Int32) {
        if case .disconnecting = state {
            // Expected exit during disconnect
            state = .disconnected
        } else if exitCode == 0 {
            // Normal exit
            state = .disconnected
        } else {
            // Unexpected exit
            if !isFailedState {
                state = .failed(.processExitedUnexpectedly(code: exitCode))
            }
        }
        onStateChange?(state)
        pty = nil
    }
}

// MARK: - Connected check
extension SSHSession {
    var isConnected: Bool {
        state == .connected
    }

    var isConnecting: Bool {
        switch state {
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return true
        default:
            return false
        }
    }
}
