//
//  SFTPListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Sidebar list for SFTP sessions and transfer history
struct SFTPListView: View {
    @State private var appState = AppState.shared
    @State private var transferHistory: [SFTPTransfer] = []
    @State private var showHostPicker = false

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            // Active sessions
            if !appState.sftpSessions.isEmpty {
                sessionsSection
            }

            // Transfer history
            if !transferHistory.isEmpty {
                historySection
            }

            if appState.sftpSessions.isEmpty && transferHistory.isEmpty {
                emptyState
            }
        }
        .sheet(isPresented: $showHostPicker) {
            SFTPHostPickerView { host in
                _ = appState.createSFTPSession(for: host)
            }
        }
        .onAppear { loadHistory() }
    }

    // MARK: - Views

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.teal, Color.teal.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("SFTP")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()

                Button {
                    showHostPicker = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("New Session")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal)
                        .shadow(color: Color.teal.opacity(0.3), radius: 6, y: 2)
                )
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ACTIVE SESSIONS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

            ForEach(Array(appState.sftpSessions.enumerated()), id: \.element.id) { index, session in
                HStack(spacing: 10) {
                    // Status dot
                    Circle()
                        .fill(session.state == .ready ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.host.displayName)
                            .font(.system(size: 13, weight: .medium))
                        Text(session.host.hostname)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(appState.selectedSFTPSessionIndex == index ? Color.teal.opacity(0.1) : Color.clear)
                        .padding(.horizontal, 8)
                )
                .onTapGesture {
                    appState.selectedSFTPSessionIndex = index
                }
            }

            Divider()
                .padding(.top, 8)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("RECENT TRANSFERS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(transferHistory.prefix(20)) { transfer in
                        HStack(spacing: 8) {
                            Image(systemName: transfer.directionIcon)
                                .font(.system(size: 12))
                                .foregroundStyle(transfer.direction == .upload ? Color.blue : Color.green)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(transfer.fileName)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                Text(transfer.hostAlias)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }

                            Spacer()

                            statusDot(transfer.status)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.teal.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.6), Color.teal.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No SFTP Sessions")
                    .font(.system(size: 16, weight: .semibold))

                Text("Transfer files between local and remote servers")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button {
                showHostPicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("New SFTP Session")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.teal)
                    .shadow(color: Color.teal.opacity(0.3), radius: 6, y: 2)
            )
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func statusDot(_ status: SFTPTransferStatus) -> some View {
        Circle()
            .fill(statusColor(status))
            .frame(width: 6, height: 6)
    }

    private func statusColor(_ status: SFTPTransferStatus) -> Color {
        switch status {
        case .completed: return .green
        case .failed: return .red
        case .inProgress: return .teal
        case .queued: return .secondary
        case .cancelled: return .orange
        }
    }

    private func loadHistory() {
        transferHistory = (try? SFTPTransferRepository.shared.getRecent(limit: 20)) ?? []
    }
}
