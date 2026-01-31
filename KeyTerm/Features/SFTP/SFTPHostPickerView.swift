//
//  SFTPHostPickerView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Sheet for selecting a host to start an SFTP session
struct SFTPHostPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var hosts: [Host] = []
    @State private var searchText = ""
    var onSelect: (Host) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 24))
                        .foregroundStyle(.teal)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("New SFTP Session")
                            .font(.system(size: 18, weight: .semibold))
                        Text("Select a host to connect via SFTP")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }

                // Search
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
            .padding(20)

            Divider()

            // Host list
            if filteredHosts.isEmpty {
                VStack(spacing: 8) {
                    Text("No hosts found")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Text("Add hosts from the main screen first")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredHosts) { host in
                            hostRow(host)
                                .onTapGesture {
                                    onSelect(host)
                                    dismiss()
                                }

                            if host.id != filteredHosts.last?.id {
                                Divider().padding(.leading, 52)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(width: 480, height: 400)
        .onAppear {
            hosts = (try? HostRepository.shared.getAll()) ?? []
        }
    }

    private var filteredHosts: [Host] {
        if searchText.isEmpty { return hosts }
        let keyword = searchText.lowercased()
        return hosts.filter {
            $0.alias.lowercased().contains(keyword) ||
            $0.hostname.lowercased().contains(keyword) ||
            ($0.user?.lowercased().contains(keyword) ?? false)
        }
    }

    private func hostRow(_ host: Host) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.teal.opacity(0.12))
                    .frame(width: 36, height: 36)

                Image(systemName: "server.rack")
                    .font(.system(size: 16))
                    .foregroundStyle(.teal)
            }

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
                .foregroundStyle(.teal.opacity(0.5))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
