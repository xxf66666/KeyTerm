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
    case unprotectedPrivateKey(keyPath: String?)
    case processExitedUnexpectedly(code: Int32)
    case ptyError(String)

    var localizedDescription: String {
        switch self {
        case .connectionRefused:
            return String(localized: "Connection refused")
        case .connectionTimeout:
            return String(localized: "Connection timed out")
        case .authenticationFailed:
            return String(localized: "Authentication failed")
        case .hostKeyChanged:
            return String(localized: "Remote host identification has changed")
        case .unprotectedPrivateKey(let keyPath):
            if let path = keyPath {
                return String(localized: "Private key '\(path)' has insecure permissions")
            }
            return String(localized: "Private key has insecure permissions")
        case .processExitedUnexpectedly(let code):
            return String(localized: "Process exited with code \(code)")
        case .ptyError(let message):
            return String(localized: "PTY error: \(message)")
        }
    }
}

/// Manages an SSH connection session
@Observable
@MainActor
final class SSHSession: Identifiable {
    /// Unique session identifier
    let id = UUID()

    /// The host configuration
    let host: Host

    /// Current session state
    private(set) var state: SSHSessionState = .disconnected

    /// Session title (for tab display)
    var title: String

    /// Connection progress log
    let connectionLog = ConnectionLog()

    /// PTY controller
    private var pty: PTYController?

    /// Prompt detector
    private let promptDetector = PromptDetector()

    /// Background queue for prompt detection (moves regex matching off main thread)
    private let promptQueue = DispatchQueue(label: "com.keyterm.prompt", qos: .userInitiated)

    /// Tracks bytes received since last prompt to detect successful connection
    private var bytesReceivedSinceLastPrompt = 0
    /// Threshold for assuming connection is established (shell banner/prompt received)
    private static let connectedThreshold = 64

    /// Callback for terminal output data (called directly on MainActor for low latency)
    var onOutput: ((Data) -> Void)?

    /// Callback when state changes
    var onStateChange: ((SSHSessionState) -> Void)?

    /// Whether password is being remembered
    var rememberCredential = false

    /// Session recorder (nil when not recording)
    private(set) var recorder: SessionRecorder?

    /// Whether currently recording
    var isRecording: Bool {
        recorder?.isRecording ?? false
    }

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
        bytesReceivedSinceLastPrompt = 0
        connectionLog.start()
        connectionLog.addEntry(phase: .connecting, message: String(localized: "Connecting to \(host.hostname):\(host.port)..."))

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
        // Note: PTYController already dispatches to main thread, no need for Task wrapper
        // Removing double async dispatch reduces latency by ~0.2-0.5ms per callback
        pty.onDataReceived = { [weak self] data in
            self?.handleOutput(data)
        }

        pty.onProcessExit = { [weak self] exitCode in
            self?.handleProcessExit(exitCode)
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

        // Stop auto-recording before disconnect
        if isRecording {
            _ = stopRecording()
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        }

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
        recorder?.recordInput(data)
        pty?.write(data)
    }

    /// Write string to the terminal
    func write(_ string: String) {
        if let data = string.data(using: .utf8) {
            recorder?.recordInput(data)
        }
        pty?.write(string)
    }

    /// Send a snippet command to the terminal
    func sendSnippet(_ snippet: Snippet, appendNewline: Bool = false) {
        let command = snippet.render(with: host)
        if appendNewline {
            write(command + "\n")
        } else {
            write(command)
        }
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
        recorder?.recordResize(cols: Int(cols), rows: Int(rows))
        pty?.setTerminalSize(cols: cols, rows: rows)
    }

    // MARK: - Recording

    /// Start recording the session
    func startRecording() {
        guard recorder == nil else { return }
        let recordingId = UUID()
        let filePath = SessionRecordingRepository.newRecordingPath(id: recordingId)
        let cols = Int(pty?.terminalSize.cols ?? 80)
        let rows = Int(pty?.terminalSize.rows ?? 24)

        let rec = SessionRecorder(
            recordingId: recordingId,
            filePath: filePath,
            cols: cols,
            rows: rows,
            hostTitle: host.connectionString
        )
        recorder = rec
        rec.start()

        // Save metadata to database
        let recording = SessionRecording(
            id: recordingId,
            hostId: host.id,
            hostAlias: host.displayName,
            hostname: host.hostname,
            title: "",
            filePath: filePath,
            terminalCols: cols,
            terminalRows: rows
        )
        try? SessionRecordingRepository.shared.save(recording)
    }

    /// Stop recording the session
    func stopRecording() -> SessionRecording? {
        guard let rec = recorder else { return nil }
        let stats = rec.stop()
        recorder = nil

        // Update metadata with duration and file size
        let filePath = rec.filePath
        guard var recording = try? SessionRecordingRepository.shared.getAll().first(where: { $0.filePath == filePath }) else {
            return nil
        }
        recording.duration = stats.duration
        recording.fileSize = stats.fileSize
        try? SessionRecordingRepository.shared.save(recording)
        return recording
    }

    // MARK: - Private

    private var isFailedState: Bool {
        if case .failed = state {
            return true
        }
        return false
    }

    private func handleOutput(_ data: Data) {
        // Forward to terminal view directly (low latency critical path)
        // Note: We're already on MainActor, so this is synchronous
        onOutput?(data)

        // Record output if recording
        recorder?.recordOutput(data)

        // Track bytes to detect successful connection
        if state == .connecting {
            bytesReceivedSinceLastPrompt += data.count
        }

        // Check for prompts in background (moves regex matching off main thread)
        // This reduces main thread blocking by ~0.5-2ms per data chunk
        promptQueue.async { [weak self] in
            guard let self = self else { return }
            if let promptType = self.promptDetector.feed(data) {
                DispatchQueue.main.async {
                    self.bytesReceivedSinceLastPrompt = 0
                    self.handlePrompt(promptType)
                }
            } else {
                // No prompt detected - if enough output received, we're likely connected
                DispatchQueue.main.async {
                    if self.state == .connecting,
                       self.bytesReceivedSinceLastPrompt >= Self.connectedThreshold {
                        self.state = .connected
                        self.onStateChange?(self.state)
                        self.connectionLog.markConnected()
                        // Auto-start recording on successful connection
                        self.startRecording()
                    }
                }
            }
        }
    }

    private func handlePrompt(_ promptType: PromptDetector.PromptType) {
        switch promptType {
        case .password:
            connectionLog.addEntry(phase: .authenticating, message: String(localized: "Password authentication requested"))
            // Try auto-fill from keychain asynchronously
            // This moves the 5-50ms Keychain query off the main thread
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                let savedPassword = KeychainManager.shared.getPassword(for: self.host)

                await MainActor.run {
                    if let password = savedPassword {
                        self.write(password + "\n")
                        self.promptDetector.clear()
                    } else {
                        self.state = .waitingForPassword
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .passphrase(let keyPath):
            connectionLog.addEntry(phase: .authenticating, message: String(localized: "Passphrase required for key"))
            // Try auto-fill from keychain asynchronously
            Task.detached(priority: .userInitiated) { [weak self, keyPath] in
                guard let self = self else { return }
                var savedPassphrase: String?
                if let path = keyPath {
                    savedPassphrase = KeychainManager.shared.getPassphrase(forKeyPath: path)
                }

                await MainActor.run {
                    if let passphrase = savedPassphrase {
                        self.write(passphrase + "\n")
                        self.promptDetector.clear()
                    } else {
                        self.state = .waitingForPassphrase(keyPath: keyPath)
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .hostKeyConfirm(let fingerprint):
            connectionLog.addEntry(phase: .hostKeyVerification, message: String(localized: "Verifying host key..."))
            state = .waitingForHostKeyConfirm(fingerprint: fingerprint)
            onStateChange?(state)

        case .hostKeyChanged:
            connectionLog.markFailed(message: String(localized: "Host key has changed"))
            state = .failed(.hostKeyChanged)
            onStateChange?(state)
            disconnect()

        case .unprotectedPrivateKey(let keyPath):
            connectionLog.markFailed(message: String(localized: "Private key has insecure permissions"))
            state = .failed(.unprotectedPrivateKey(keyPath: keyPath))
            onStateChange?(state)
            disconnect()

        case .connectionRefused:
            connectionLog.markFailed(message: String(localized: "Connection refused"))
            state = .failed(.connectionRefused)
            onStateChange?(state)

        case .connectionTimeout:
            connectionLog.markFailed(message: String(localized: "Connection timed out"))
            state = .failed(.connectionTimeout)
            onStateChange?(state)

        case .authenticationFailed:
            connectionLog.markFailed(message: String(localized: "Authentication failed"))
            state = .failed(.authenticationFailed)
            onStateChange?(state)
        }
    }

    private func handleProcessExit(_ exitCode: Int32) {
        // Stop auto-recording on process exit
        if isRecording {
            _ = stopRecording()
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        }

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
