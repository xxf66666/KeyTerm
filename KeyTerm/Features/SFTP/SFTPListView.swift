//
//  SFTPListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Sidebar list for SFTP: shows active sessions and all connectable hosts
struct SFTPListView: View {
    @State private var appState = AppState.shared
    @State private var hosts: [Host] = []
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            // Active sessions
            if !appState.sftpSessions.isEmpty {
                sessionsSection
            }

            // Host list
            hostListSection

            Spacer(minLength: 0)
        }
        .onAppear { loadHosts() }
        .onReceive(NotificationCenter.default.publisher(for: .hostsDidChange)) { _ in
            loadHosts()
        }
    }

    // MARK: - Filtered Hosts

    private var filteredHosts: [Host] {
        let list: [Host]
        if searchText.isEmpty {
            list = hosts
        } else {
            let keyword = searchText.lowercased()
            list = hosts.filter {
                $0.alias.lowercased().contains(keyword) ||
                $0.hostname.lowercased().contains(keyword) ||
                ($0.user?.lowercased().contains(keyword) ?? false)
            }
        }
        // Exclude hosts that already have an active SFTP session
        let activeHostIds = Set(appState.sftpSessions.map(\.host.id))
        return list.filter { !activeHostIds.contains($0.id) }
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
            }

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search hosts...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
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
                .padding(.top, 10)
                .padding(.bottom, 6)

            ForEach(Array(appState.sftpSessions.enumerated()), id: \.element.id) { index, session in
                HStack(spacing: 10) {
                    // Status dot
                    Circle()
                        .fill(session.state == .ready ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)

                    HostIconView(iconName: session.host.iconName, size: 16)
                        .foregroundStyle(.teal)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.host.displayName)
                            .font(.system(size: 13, weight: .medium))
                        Text(session.host.connectionString)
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
                .padding(.top, 6)
        }
    }

    private var hostListSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("HOSTS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)

            if filteredHosts.isEmpty {
                VStack(spacing: 8) {
                    if hosts.isEmpty {
                        Text("No hosts configured")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text("Add hosts from the sidebar first")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    } else {
                        Text("No matching hosts")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredHosts) { host in
                            hostRow(host)

                            if host.id != filteredHosts.last?.id {
                                Divider().padding(.leading, 52)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func hostRow(_ host: Host) -> some View {
        HStack(spacing: 10) {
            HostIconView(iconName: host.iconName, size: 18)
                .foregroundStyle(.teal.opacity(0.8))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal.opacity(0.08))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(host.displayName)
                    .font(.system(size: 13, weight: .medium))

                Text(host.connectionString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "arrow.right.circle")
                .font(.system(size: 14))
                .foregroundStyle(.teal.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            _ = appState.createSFTPSession(for: host)
        }
    }

    // MARK: - Data

    private func loadHosts() {
        hosts = (try? HostRepository.shared.getAll()) ?? []
    }
}

extension Notification.Name {
    static let hostsDidChange = Notification.Name("hostsDidChange")
}
