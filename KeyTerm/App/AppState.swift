//
//  AppState.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

/// Global application state
@Observable
@MainActor
final class AppState {
    /// Shared instance
    static let shared = AppState()

    /// Currently active sessions
    var sessions: [SSHSession] = []

    /// Currently selected session index
    var selectedSessionIndex: Int?

    /// Show password input sheet
    var showPasswordInput = false

    /// Show host key confirm alert
    var showHostKeyConfirm = false

    /// Show host key changed alert
    var showHostKeyChangedAlert = false

    /// Host that triggered the host key changed error
    var hostKeyChangedHost: Host?

    /// Show unprotected private key alert
    var showUnprotectedKeyAlert = false

    /// The private key path that has permission issues
    var unprotectedKeyPath: String?

    /// Show connection validation alert
    var showConnectionValidationAlert = false

    /// Connection validation message
    var connectionValidationMessage: String?

    /// Currently selected sidebar section
    var selectedSidebarSection: SidebarSection = .allHosts

    /// Currently selected identity ID (for detail view)
    var selectedIdentityId: UUID?

    /// Currently selected snippet ID (for detail view)
    var selectedSnippetId: UUID?

    /// Currently selected recording ID (for detail view)
    var selectedRecordingId: UUID?

    /// SFTP sessions
    var sftpSessions: [SFTPController] = []

    /// Currently selected SFTP session index
    var selectedSFTPSessionIndex: Int?

    // MARK: - Terminal Appearance

    /// App language preference: "system", "en", "zh-Hans"
    var appLanguage: String {
        didSet {
            UserDefaults.standard.set(appLanguage, forKey: "appLanguage")
            Self.applyProcessLanguage(appLanguage)
        }
    }

    /// Resolved locale based on language preference
    var appLocale: Locale? {
        appLanguage == "system" ? nil : Locale(identifier: appLanguage)
    }

    /// Set process-level language so String(localized:) and Bundle also respect the choice
    static func applyProcessLanguage(_ language: String) {
        if language == "system" {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([language], forKey: "AppleLanguages")
        }
    }

    /// Selected terminal theme ID (persisted to UserDefaults)
    var selectedThemeId: String {
        didSet {
            UserDefaults.standard.set(selectedThemeId, forKey: "selectedThemeId")
        }
    }

    /// Terminal font size (persisted to UserDefaults)
    var terminalFontSize: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(terminalFontSize), forKey: "terminalFontSize")
        }
    }

    /// Resolved theme for the current selection
    var selectedTheme: TerminalTheme {
        TerminalTheme.theme(for: selectedThemeId)
    }

    /// Resolved monospaced font at the current size
    var terminalFont: NSFont {
        .monospacedSystemFont(ofSize: terminalFontSize, weight: .regular)
    }

    /// Auth state convenience accessor
    var authState: AuthState { AuthState.shared }

    /// Sync engine convenience accessor
    var syncEngine: SyncEngine { SyncEngine.shared }

    private init() {
        let storedLanguage = UserDefaults.standard.string(forKey: "appLanguage")
        self.appLanguage = storedLanguage ?? "system"

        let storedThemeId = UserDefaults.standard.string(forKey: "selectedThemeId")
        self.selectedThemeId = storedThemeId ?? TerminalTheme.defaultThemeId

        let storedFontSize = UserDefaults.standard.double(forKey: "terminalFontSize")
        self.terminalFontSize = storedFontSize > 0 ? CGFloat(storedFontSize) : Constants.Terminal.defaultFontSize
    }

    // MARK: - Session Management

    /// Create and add a new session for a host
    func createSession(for host: Host) -> SSHSession {
        let session = SSHSession(host: host)

        // Set up state change handler
        session.onStateChange = { [weak self] newState in
            Task { @MainActor in
                self?.handleSessionStateChange(session, newState: newState)
            }
        }

        sessions.append(session)
        selectedSessionIndex = sessions.count - 1

        // Start connection (moved from SwiftTermView.makeNSView to avoid
        // reconnecting when SwiftUI recreates the view)
        session.connect()

        return session
    }

    /// Validate and connect to a host
    @discardableResult
    func createSessionIfValid(for host: Host) -> SSHSession? {
        if let message = validateConnection(for: host) {
            connectionValidationMessage = message
            showConnectionValidationAlert = true
            return nil
        }

        return createSession(for: host)
    }

    /// Remove a session
    func removeSession(at index: Int) {
        guard sessions.indices.contains(index) else { return }

        let session = sessions[index]
        session.disconnect()
        sessions.remove(at: index)

        if let selected = selectedSessionIndex {
            if selected >= sessions.count {
                selectedSessionIndex = sessions.isEmpty ? nil : sessions.count - 1
            }
        }
    }

    /// Remove current session
    func removeCurrentSession() {
        guard let index = selectedSessionIndex else { return }
        removeSession(at: index)
    }

    /// Current session
    var currentSession: SSHSession? {
        guard let index = selectedSessionIndex,
              sessions.indices.contains(index) else {
            return nil
        }
        return sessions[index]
    }

    // MARK: - State Handling

    private func handleSessionStateChange(_ session: SSHSession, newState: SSHSessionState) {
        switch newState {
        case .waitingForPassword:
            showPasswordInput = true

        case .waitingForPassphrase:
            showPasswordInput = true

        case .waitingForHostKeyConfirm:
            showHostKeyConfirm = true

        case .connected:
            showPasswordInput = false
            showHostKeyConfirm = false

        case .failed(let error):
            showPasswordInput = false
            showHostKeyConfirm = false
            // Handle host key changed error specially
            if case .hostKeyChanged = error {
                print("[KeyTerm] Host key changed detected for: \(session.host.hostname)")
                hostKeyChangedHost = session.host
                showHostKeyChangedAlert = true
            }
            // Handle unprotected private key error
            if case .unprotectedPrivateKey(let keyPath) = error {
                print("[KeyTerm] Unprotected private key detected: \(keyPath ?? "unknown")")
                unprotectedKeyPath = keyPath
                showUnprotectedKeyAlert = true
            }

        default:
            break
        }
    }

    // MARK: - Connection Validation

    func validateConnection(for host: Host) -> String? {
        let trimmedHost = host.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.isEmpty {
            return String(localized: "Hostname is required.")
        }

        if host.port < 1 || host.port > 65535 {
            return String(localized: "Port must be between 1 and 65535.")
        }

        if let identityId = host.identityId {
            guard let identity = try? IdentityRepository.shared.get(id: identityId) else {
                return String(localized: "Selected identity no longer exists. Please reselect it.")
            }

            if identity.type == .keyfile {
                guard identity.keyPathBookmark != nil else {
                    return String(localized: "Key file is missing. Please reselect the private key.")
                }

                guard let keyURL = try? IdentityRepository.shared.resolvePath(for: identity) else {
                    return String(localized: "Key file cannot be resolved. Please reselect the private key.")
                }

                if !FileManager.default.fileExists(atPath: keyURL.path) {
                    return String(localized: "Key file not found at: \(keyURL.path)")
                }

                if !IdentityRepository.shared.validateKeyfile(for: identity) {
                    return String(localized: "Key file is not accessible. Please reselect the private key.")
                }
            }
        }

        return nil
    }

    func dismissConnectionValidationAlert() {
        connectionValidationMessage = nil
        showConnectionValidationAlert = false
    }

    // MARK: - Host Key Changed Handling

    /// Remove the old host key from known_hosts and reconnect
    func fixHostKeyAndReconnect() {
        guard let host = hostKeyChangedHost else { return }

        // Run ssh-keygen to remove the old key
        let hostname = host.hostname
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-R", hostname]

        // Suppress output
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()

            // If successful, reconnect
            if process.terminationStatus == 0 {
                // Find and reconnect the session
                if let session = currentSession, session.host.id == host.id {
                    session.reconnect()
                }
            }
        } catch {
            print("Failed to remove host key: \(error)")
        }

        hostKeyChangedHost = nil
        showHostKeyChangedAlert = false
    }

    /// Dismiss the host key changed alert without fixing
    func dismissHostKeyChangedAlert() {
        hostKeyChangedHost = nil
        showHostKeyChangedAlert = false
    }

    // MARK: - Unprotected Private Key Handling

    /// Import the private key into app storage and reconnect
    func fixUnprotectedKeyAndReconnect() {
        guard let keyPath = unprotectedKeyPath else { return }
        do {
            if let identity = try IdentityRepository.shared.findKeyfileIdentity(matchingPath: keyPath),
               let bookmark = identity.keyPathBookmark {
                var sourceName = identity.keyDisplayName
                let importedURL = try BookmarkManager.shared.withAccess(to: bookmark) { sourceURL in
                    sourceName = sourceName ?? sourceURL.lastPathComponent
                    return try PrivateKeyStore.shared.importKey(
                        from: sourceURL,
                        identityId: identity.id,
                        displayName: sourceName
                    )
                }

                let newBookmark = try BookmarkManager.shared.createBookmark(for: importedURL)
                var updatedIdentity = identity
                updatedIdentity.keyPathBookmark = newBookmark
                if updatedIdentity.keyDisplayName == nil {
                    updatedIdentity.keyDisplayName = sourceName
                }
                try IdentityRepository.shared.update(updatedIdentity)

                if let session = currentSession {
                    session.reconnect()
                }
            } else {
                print("[KeyTerm] No matching identity for key path: \(keyPath)")
            }
        } catch {
            print("[KeyTerm] Failed to import key to app storage: \(error)")
        }

        unprotectedKeyPath = nil
        showUnprotectedKeyAlert = false
    }

    /// Dismiss the unprotected key alert without fixing
    func dismissUnprotectedKeyAlert() {
        unprotectedKeyPath = nil
        showUnprotectedKeyAlert = false
    }
}

// MARK: - Sidebar Section
enum SidebarSection: Hashable {
    case group(UUID)
    case allHosts
    case keys
    case snippets
    case recordings
    case sftp
}

// MARK: - SFTP Session Management
extension AppState {
    /// Create a new SFTP session for a host
    func createSFTPSession(for host: Host) -> SFTPController {
        let controller = SFTPController(host: host)
        sftpSessions.append(controller)
        selectedSFTPSessionIndex = sftpSessions.count - 1
        selectedSidebarSection = .sftp
        controller.connect()
        return controller
    }

    /// Remove an SFTP session
    func removeSFTPSession(at index: Int) {
        guard sftpSessions.indices.contains(index) else { return }
        let session = sftpSessions[index]
        session.disconnect()
        sftpSessions.remove(at: index)

        if let selected = selectedSFTPSessionIndex {
            if selected >= sftpSessions.count {
                selectedSFTPSessionIndex = sftpSessions.isEmpty ? nil : sftpSessions.count - 1
            }
        }
    }

    /// Current SFTP session
    var currentSFTPSession: SFTPController? {
        guard let index = selectedSFTPSessionIndex,
              sftpSessions.indices.contains(index) else {
            return nil
        }
        return sftpSessions[index]
    }
}
