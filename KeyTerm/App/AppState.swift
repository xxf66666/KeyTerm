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

    /// Show command palette
    var showCommandPalette = false

    /// Show password input sheet
    var showPasswordInput = false

    /// Show host key confirm alert
    var showHostKeyConfirm = false

    /// Currently selected sidebar section
    var selectedSidebarSection: SidebarSection = .allHosts

    private init() {}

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
        return session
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

        case .failed:
            showPasswordInput = false
            showHostKeyConfirm = false

        default:
            break
        }
    }
}

// MARK: - Sidebar Section
enum SidebarSection: Hashable {
    case favorites
    case recent
    case group(UUID)
    case allHosts
}
