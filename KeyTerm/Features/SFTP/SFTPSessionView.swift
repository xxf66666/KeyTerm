//
//  SFTPSessionView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Complete SFTP session view: browser + transfer queue + status bar
struct SFTPSessionView: View {
    @State private var appState = AppState.shared

    var body: some View {
        Group {
            if let controller = appState.currentSFTPSession {
                sessionContent(controller)
            } else {
                sftpEmptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sessionContent(_ controller: SFTPController) -> some View {
        VStack(spacing: 0) {
            // Connection status bar
            sftpStatusBar(controller)

            if case .ready = controller.state {
                // Browser
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Transfer queue
                transferQueueView(controller)
            } else if case .executing = controller.state {
                // Still show the browser while commands are executing
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                transferQueueView(controller)
            } else if case .transferring = controller.state {
                // Still show the browser during transfer
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                transferQueueView(controller)
            } else if case .failed(let error) = controller.state {
                sftpErrorState(error, controller: controller)
            } else {
                sftpConnectingState(controller)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Status Bar

    private func sftpStatusBar(_ controller: SFTPController) -> some View {
        HStack(spacing: 12) {
            // Status dot
            ZStack {
                Circle()
                    .fill(sftpStatusColor(controller).opacity(0.2))
                    .frame(width: 16, height: 16)
                    .blur(radius: 4)

                Circle()
                    .fill(sftpStatusColor(controller))
                    .frame(width: 8, height: 8)
            }

            Text(sftpStatusText(controller))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer()

            if case .ready = controller.state {
                Text("SFTP")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.teal.opacity(0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.teal.opacity(0.1))
                    )
            }

            // Disconnect button
            Button {
                controller.disconnect()
                if let index = appState.selectedSFTPSessionIndex {
                    appState.removeSFTPSession(at: index)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 10))
                    Text("Disconnect")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.red.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.5))
        )
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .bottom
        )
    }

    private func sftpStatusColor(_ controller: SFTPController) -> Color {
        switch controller.state {
        case .ready, .executing, .transferring:
            return Color(red: 0.2, green: 0.9, blue: 0.6)
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return Color(red: 1.0, green: 0.8, blue: 0.0)
        case .disconnected:
            return Color.secondary.opacity(0.5)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        }
    }

    private func sftpStatusText(_ controller: SFTPController) -> String {
        switch controller.state {
        case .ready: return "● \(controller.host.hostname)"
        case .executing: return String(localized: "⟳ Executing command...")
        case .transferring: return String(localized: "↕ Transferring...")
        case .connecting: return String(localized: "⟳ Connecting...")
        case .waitingForPassword: return String(localized: "🔐 Password required")
        case .waitingForPassphrase: return String(localized: "🔑 Passphrase required")
        case .waitingForHostKeyConfirm: return String(localized: "⚠️  Host key verification")
        case .disconnected: return String(localized: "○ Disconnected")
        case .failed(let error): return "✗ \(error)"
        }
    }

    // MARK: - Actions

    private func transferQueueView(_ controller: SFTPController) -> some View {
        SFTPTransferQueueView(
            transfers: controller.activeTransfers,
            onRetry: { transfer in
                retryTransfer(transfer, controller: controller)
            }
        )
    }

    private func retryTransfer(_ transfer: SFTPTransfer, controller: SFTPController) {
        if transfer.direction == .upload {
            controller.upload(localPath: transfer.localPath, remotePath: transfer.remotePath)
        } else {
            controller.download(remotePath: transfer.remotePath, localPath: transfer.localPath)
        }
    }

    // MARK: - States

    private var sftpEmptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.1), Color.teal.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                Circle()
                    .stroke(Color.teal.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.5), Color.teal.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No SFTP Sessions")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Create a new SFTP session from the sidebar or use the SFTP button in the tab bar")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }

    private func sftpConnectingState(_ controller: SFTPController) -> some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
            Text("Connecting to \(controller.host.hostname)...")
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sftpErrorState(_ error: String, controller: SFTPController) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.red.opacity(0.6))

            Text(error)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            Button {
                controller.connect()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    Text("Retry")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal)
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
