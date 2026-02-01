//
//  SFTPController.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// SFTP session state machine
enum SFTPState: Equatable {
    case disconnected
    case connecting
    case waitingForPassword
    case waitingForPassphrase(keyPath: String?)
    case waitingForHostKeyConfirm(fingerprint: String?)
    case ready
    case executing
    case transferring
    case failed(String)
}

/// Manages an SFTP session via PTY-based /usr/bin/sftp
@Observable
@MainActor
final class SFTPController: Identifiable {
    let id = UUID()
    let host: Host

    private(set) var state: SFTPState = .disconnected
    private(set) var currentPath: String = "/"
    private(set) var entries: [SFTPFileEntry] = []
    private(set) var activeTransfers: [SFTPTransfer] = []

    /// Title for display
    var title: String { host.displayName }

    // Callbacks
    var onStateChange: ((SFTPState) -> Void)?

    // Private
    private var pty: PTYController?
    private let promptDetector = PromptDetector()
    private var outputBuffer = ""
    private var commandQueue: [(command: String, completion: ((String) -> Void)?)] = []
    private var currentCompletion: ((String) -> Void)?
    private var isProcessingCommand = false

    init(host: Host) {
        self.host = host
    }

    // MARK: - Connection

    func connect() {
        guard state == .disconnected || isFailedState else { return }

        state = .connecting
        onStateChange?(state)
        outputBuffer = ""

        // Resolve identity
        var identity: Identity?
        if let identityId = host.identityId {
            identity = try? IdentityRepository.shared.get(id: identityId)
        }

        let args = SSHCommandBuilder.buildSFTPArguments(for: host, identity: identity)

        let pty = PTYController()
        self.pty = pty

        pty.onDataReceived = { [weak self] data in
            self?.handleOutput(data)
        }

        pty.onProcessExit = { [weak self] exitCode in
            self?.handleProcessExit(exitCode)
        }

        do {
            try pty.start(path: Constants.SFTP.sftpPath, arguments: args)
        } catch {
            state = .failed(String(localized: "PTY error: \(error.localizedDescription)"))
            onStateChange?(state)
        }
    }

    func disconnect() {
        guard state != .disconnected else { return }
        pty?.write("bye\n")
        pty?.stop()
        pty = nil
        state = .disconnected
        onStateChange?(state)
    }

    // MARK: - Commands

    /// List directory contents
    func listDirectory(_ path: String? = nil) {
        let targetPath = path ?? currentPath
        executeCommand("ls -la \"\(targetPath)\"") { [weak self] output in
            guard let self else { return }
            self.entries = SFTPOutputParser.parseDirectoryListing(output)
        }
    }

    /// Change directory
    func changeDirectory(_ path: String) {
        executeCommand("cd \"\(path)\"") { [weak self] _ in
            guard let self else { return }
            // Get new path
            self.executeCommand("pwd") { [weak self] output in
                guard let self else { return }
                if let newPath = SFTPOutputParser.parsePwd(output) {
                    self.currentPath = newPath
                }
                self.listDirectory()
            }
        }
    }

    /// Get current working directory
    func pwd() {
        executeCommand("pwd") { [weak self] output in
            guard let self else { return }
            if let path = SFTPOutputParser.parsePwd(output) {
                self.currentPath = path
            }
        }
    }

    /// Create directory
    func mkdir(_ name: String) {
        executeCommand("mkdir \"\(name)\"") { [weak self] _ in
            self?.listDirectory()
        }
    }

    /// Remove file or directory
    func remove(_ name: String, isDirectory: Bool) {
        let cmd = isDirectory ? "rmdir \"\(name)\"" : "rm \"\(name)\""
        executeCommand(cmd) { [weak self] _ in
            self?.listDirectory()
        }
    }

    /// Download file or directory
    func download(remotePath: String, localPath: String, isDirectory: Bool = false) {
        let transfer = SFTPTransfer(
            hostId: host.id,
            hostAlias: host.displayName,
            direction: .download,
            localPath: localPath,
            remotePath: remotePath,
            fileName: (remotePath as NSString).lastPathComponent,
            status: .inProgress
        )
        activeTransfers.append(transfer)
        try? SFTPTransferRepository.shared.save(transfer)

        state = .transferring
        onStateChange?(state)

        let cmd = isDirectory ? "get -r \"\(remotePath)\" \"\(localPath)\"" : "get \"\(remotePath)\" \"\(localPath)\""
        executeCommand(cmd) { [weak self] output in
            guard let self else { return }
            self.state = .ready
            self.onStateChange?(self.state)

            if let error = SFTPOutputParser.detectError(output) {
                var failed = transfer
                failed.status = .failed
                failed.errorMessage = error
                try? SFTPTransferRepository.shared.markFailed(transfer, error: error)
                self.updateActiveTransfer(failed)
            } else {
                var completed = transfer
                completed.status = .completed
                completed.bytesTransferred = completed.fileSize
                try? SFTPTransferRepository.shared.markCompleted(transfer)
                self.updateActiveTransfer(completed)
            }
        }
    }

    /// Upload file or directory
    func upload(localPath: String, remotePath: String, isDirectory: Bool = false) {
        let fileName = (localPath as NSString).lastPathComponent
        let transfer = SFTPTransfer(
            hostId: host.id,
            hostAlias: host.displayName,
            direction: .upload,
            localPath: localPath,
            remotePath: remotePath,
            fileName: fileName,
            status: .inProgress
        )
        activeTransfers.append(transfer)
        try? SFTPTransferRepository.shared.save(transfer)

        state = .transferring
        onStateChange?(state)

        let cmd = isDirectory ? "put -r \"\(localPath)\" \"\(remotePath)\"" : "put \"\(localPath)\" \"\(remotePath)\""
        executeCommand(cmd) { [weak self] output in
            guard let self else { return }
            self.state = .ready
            self.onStateChange?(self.state)

            if let error = SFTPOutputParser.detectError(output) {
                var failed = transfer
                failed.status = .failed
                failed.errorMessage = error
                try? SFTPTransferRepository.shared.markFailed(transfer, error: error)
                self.updateActiveTransfer(failed)
            } else {
                var completed = transfer
                completed.status = .completed
                completed.bytesTransferred = completed.fileSize
                try? SFTPTransferRepository.shared.markCompleted(transfer)
                self.updateActiveTransfer(completed)
                self.listDirectory()
            }
        }
    }

    /// Send password for authentication
    func sendPassword(_ password: String) {
        guard state == .waitingForPassword else { return }
        pty?.write(password + "\n")
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// Send passphrase for key authentication
    func sendPassphrase(_ passphrase: String, forKeyPath keyPath: String?) {
        guard case .waitingForPassphrase = state else { return }
        pty?.write(passphrase + "\n")
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// Accept host key
    func sendHostKeyResponse(accept: Bool) {
        guard case .waitingForHostKeyConfirm = state else { return }
        pty?.write(accept ? "yes\n" : "no\n")
        if accept {
            state = .connecting
        } else {
            disconnect()
        }
        onStateChange?(state)
        promptDetector.clear()
    }

    // MARK: - Private

    private var isFailedState: Bool {
        if case .failed = state { return true }
        return false
    }

    private func executeCommand(_ command: String, completion: ((String) -> Void)? = nil) {
        commandQueue.append((command: command, completion: completion))
        processNextCommand()
    }

    private func processNextCommand() {
        guard !isProcessingCommand, !commandQueue.isEmpty, state == .ready || state == .transferring else { return }

        isProcessingCommand = true
        let next = commandQueue.removeFirst()
        currentCompletion = next.completion
        outputBuffer = ""

        if state == .ready {
            state = .executing
            onStateChange?(state)
        }

        pty?.write(next.command + "\n")
    }

    private func handleOutput(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        outputBuffer += text

        // During connection phase, check for prompts
        if isWaitingForAuth {
            if let promptType = promptDetector.feed(data) {
                handlePrompt(promptType)
                return
            }

            // Check if we got the sftp> prompt (connection successful)
            if SFTPOutputParser.isPrompt(outputBuffer) {
                state = .ready
                onStateChange?(state)
                outputBuffer = ""
                promptDetector.clear()

                // Chain: pwd first, then listDirectory after currentPath is updated
                executeCommand("pwd") { [weak self] output in
                    guard let self else { return }
                    if let path = SFTPOutputParser.parsePwd(output) {
                        self.currentPath = path
                    }
                    self.listDirectory()
                }
                return
            }
        }

        // During command execution, check for sftp> prompt (command completed)
        if state == .executing || state == .transferring {
            if SFTPOutputParser.isPrompt(text) || SFTPOutputParser.isPrompt(outputBuffer) {
                let result = outputBuffer
                let completion = currentCompletion
                currentCompletion = nil
                outputBuffer = ""
                isProcessingCommand = false

                if state == .executing {
                    state = .ready
                    onStateChange?(state)
                }

                completion?(result)
                processNextCommand()
            }
        }
    }

    private var isWaitingForAuth: Bool {
        switch state {
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return true
        default:
            return false
        }
    }

    private func handlePrompt(_ promptType: PromptDetector.PromptType) {
        switch promptType {
        case .password:
            // Try auto-fill from keychain
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                let savedPassword = KeychainManager.shared.getPassword(for: self.host)
                await MainActor.run {
                    if let password = savedPassword {
                        self.pty?.write(password + "\n")
                        self.promptDetector.clear()
                    } else {
                        self.state = .waitingForPassword
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .passphrase(let keyPath):
            Task.detached(priority: .userInitiated) { [weak self, keyPath] in
                guard let self = self else { return }
                var savedPassphrase: String?
                if let path = keyPath {
                    savedPassphrase = KeychainManager.shared.getPassphrase(forKeyPath: path)
                }
                await MainActor.run {
                    if let passphrase = savedPassphrase {
                        self.pty?.write(passphrase + "\n")
                        self.promptDetector.clear()
                    } else {
                        self.state = .waitingForPassphrase(keyPath: keyPath)
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .hostKeyConfirm(let fingerprint):
            state = .waitingForHostKeyConfirm(fingerprint: fingerprint)
            onStateChange?(state)

        case .hostKeyChanged:
            state = .failed(String(localized: "Host key has changed"))
            onStateChange?(state)
            disconnect()

        case .connectionRefused:
            state = .failed(String(localized: "Connection refused"))
            onStateChange?(state)

        case .connectionTimeout:
            state = .failed(String(localized: "Connection timed out"))
            onStateChange?(state)

        case .authenticationFailed:
            state = .failed(String(localized: "Authentication failed"))
            onStateChange?(state)

        default:
            break
        }
    }

    private func handleProcessExit(_ exitCode: Int32) {
        if state != .disconnected {
            state = .disconnected
            onStateChange?(state)
        }
        pty = nil
    }

    private func updateActiveTransfer(_ transfer: SFTPTransfer) {
        if let index = activeTransfers.firstIndex(where: { $0.id == transfer.id }) {
            activeTransfers[index] = transfer
        }
    }

    /// Safely join path components, avoiding double slashes
    func joinPath(_ base: String, _ name: String) -> String {
        if base == "/" { return "/\(name)" }
        return "\(base)/\(name)"
    }
}
