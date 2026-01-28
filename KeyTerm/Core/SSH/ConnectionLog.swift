//
//  ConnectionLog.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import Foundation

/// Tracks connection progress with timestamped log entries
@Observable
@MainActor
final class ConnectionLog {
    struct Entry: Identifiable {
        let id = UUID()
        let phase: Phase
        let message: String
        let timestamp: Date
        var status: Status

        enum Status {
            case inProgress
            case completed
            case failed
        }
    }

    enum Phase: String {
        case starting = "Starting"
        case connecting = "Connecting"
        case hostKeyVerification = "Host Key Verification"
        case authenticating = "Authenticating"
        case connected = "Connected"
        case failed = "Failed"
    }

    private(set) var entries: [Entry] = []
    private(set) var isActive = false

    func start() {
        entries = []
        isActive = true
        addEntry(phase: .starting, message: "Initializing SSH connection...")
    }

    func addEntry(phase: Phase, message: String) {
        // Mark previous in-progress entry as completed
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .completed
        }

        let entry = Entry(
            phase: phase,
            message: message,
            timestamp: Date(),
            status: phase == .connected || phase == .failed ? .completed : .inProgress
        )
        entries.append(entry)
    }

    func markFailed(message: String) {
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .failed
        }
        addEntry(phase: .failed, message: message)
        isActive = false
    }

    func markConnected() {
        if let lastIndex = entries.indices.last,
           entries[lastIndex].status == .inProgress {
            entries[lastIndex].status = .completed
        }
        addEntry(phase: .connected, message: "Connection established")
        isActive = false
    }

    func reset() {
        entries = []
        isActive = false
    }
}
