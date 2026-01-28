//
//  HostListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

/// View displaying a list of hosts based on the selected section
struct HostListView: View {
    let section: SidebarSection
    @State private var appState = AppState.shared
    @State private var hosts: [Host] = []
    @State private var searchText = ""
    @State private var selectedHost: Host?
    @State private var showingEditor = false
    @State private var editingHost: Host?
    @State private var showingDeleteAlert = false
    @State private var hostToDelete: Host?

    var body: some View {
        VStack(spacing: 0) {
            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)

                TextField("Search by name or IP...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))

            Divider()

            // Host list
            if filteredHosts.isEmpty {
                emptyState
            } else {
                List(selection: $selectedHost) {
                    ForEach(filteredHosts) { host in
                        HostRowView(host: host)
                            .tag(host)
                            .contextMenu {
                                hostContextMenu(for: host)
                            }
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(sectionTitle)
        .sheet(isPresented: $showingEditor) {
            HostEditorView(host: editingHost) { savedHost in
                if let saved = savedHost {
                    try? HostRepository.shared.save(saved)
                    loadHosts()
                }
            }
        }
        .alert("Delete Host", isPresented: $showingDeleteAlert, presenting: hostToDelete) { host in
            Button("Delete", role: .destructive) {
                deleteHost(host)
            }
            Button("Cancel", role: .cancel) {}
        } message: { host in
            Text("Are you sure you want to delete \"\(host.displayName)\"? This action cannot be undone.")
        }
        .onAppear {
            loadHosts()
        }
        .onChange(of: section) { _, _ in
            loadHosts()
        }
        .onDoubleClick {
            if let host = selectedHost {
                connectToHost(host)
            }
        }
    }

    // MARK: - Computed Properties

    private var sectionTitle: String {
        switch section {
        case .favorites:
            return "Favorites"
        case .recent:
            return "Recent"
        case .group:
            return "Group" // TODO: Get group name
        case .allHosts:
            return "All Hosts"
        case .keys:
            return "SSH Keys"
        }
    }

    private var filteredHosts: [Host] {
        if searchText.isEmpty {
            return hosts
        }
        let keyword = searchText.lowercased()
        return hosts.filter { host in
            host.alias.lowercased().contains(keyword) ||
            host.hostname.lowercased().contains(keyword) ||
            (host.user?.lowercased().contains(keyword) ?? false) ||
            host.tags.contains { $0.lowercased().contains(keyword) } ||
            (host.notes?.lowercased().contains(keyword) ?? false) ||
            String(host.port).contains(keyword)
        }
    }

    // MARK: - Views

    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(
                        Color.cyan.opacity(0.2),
                        lineWidth: 2
                    )
                    .frame(width: 80, height: 80)
                
                Image(systemName: emptyStateIcon)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.6), Color.cyan.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text(emptyStateTitle)
                    .font(.system(size: 16, weight: .semibold))

                Text(emptyStateMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if section == .allHosts {
                Button {
                    editingHost = nil
                    showingEditor = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Host")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan)
                        .shadow(color: Color.cyan.opacity(0.3), radius: 6, y: 2)
                )
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var emptyStateIcon: String {
        switch section {
        case .favorites: return "star"
        case .recent: return "clock"
        case .group: return "folder"
        case .allHosts: return "server.rack"
        case .keys: return "key"
        }
    }

    private var emptyStateTitle: String {
        switch section {
        case .favorites: return "No Favorites"
        case .recent: return "No Recent Connections"
        case .group: return "Empty Group"
        case .allHosts: return "No Hosts"
        case .keys: return "No SSH Keys"
        }
    }

    private var emptyStateMessage: String {
        switch section {
        case .favorites: return "Star hosts to add them to favorites"
        case .recent: return "Your recent connections will appear here"
        case .group: return "Add hosts to this group"
        case .allHosts: return "Add your first host to get started"
        case .keys: return "Add SSH keys for authentication"
        }
    }

    @ViewBuilder
    private func hostContextMenu(for host: Host) -> some View {
        Button {
            connectToHost(host)
        } label: {
            Label("Connect", systemImage: "link")
        }

        Divider()

        Button {
            toggleFavorite(host)
        } label: {
            Label(
                host.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: host.isFavorite ? "star.slash" : "star"
            )
        }

        Divider()

        Button {
            editingHost = host
            showingEditor = true
        } label: {
            Label("Edit", systemImage: "pencil")
        }

        Button(role: .destructive) {
            hostToDelete = host
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Actions

    private func loadHosts() {
        do {
            switch section {
            case .favorites:
                hosts = try HostRepository.shared.getFavorites()
            case .recent:
                hosts = try HostRepository.shared.getRecent()
            case .group(let id):
                hosts = try HostRepository.shared.getByGroup(groupId: id)
            case .allHosts:
                hosts = try HostRepository.shared.getAll()
            case .keys:
                hosts = []
            }
        } catch {
            print("Failed to load hosts: \(error)")
            hosts = []
        }
    }

    private func connectToHost(_ host: Host) {
        if appState.createSessionIfValid(for: host) != nil {
            try? HostRepository.shared.updateLastConnected(host, status: .success)
        }
    }

    private func toggleFavorite(_ host: Host) {
        try? HostRepository.shared.toggleFavorite(host)
        loadHosts()
    }

    private func deleteHost(_ host: Host) {
        try? HostRepository.shared.delete(host)
        loadHosts()
    }
}

// MARK: - Host Row View

struct HostRowView: View {
    let host: Host
    @State private var isHovering = false

    private var isAssetIcon: Bool {
        host.iconName?.hasPrefix("asset:") == true
    }

    var body: some View {
        HStack(spacing: 12) {
            // Host icon with status badge
            ZStack(alignment: .bottomTrailing) {
                if isAssetIcon {
                    // Asset logo: show directly, no background tint
                    HostIconView(iconName: host.iconName, size: 28)
                        .frame(width: 34, height: 34)
                } else {
                    // SF Symbol: neutral rounded rect background
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .frame(width: 34, height: 34)

                        HostIconView(iconName: host.iconName, size: 20)
                            .foregroundStyle(.primary.opacity(0.7))
                    }
                }

                // Status dot badge
                ZStack {
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: 10, height: 10)
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                }
                .offset(x: 2, y: 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(host.displayName)
                        .font(.system(size: 13, weight: .medium))

                    if host.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow)
                    }
                }

                Text(host.connectionString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Tags
            if !host.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(host.tags.prefix(2), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(Color.cyan.opacity(0.15))
                            )
                            .foregroundStyle(Color.cyan.opacity(0.9))
                    }
                    if host.tags.count > 2 {
                        Text("+\(host.tags.count - 2)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            
            // Hover indicator
            if isHovering {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.cyan.opacity(0.6))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color(nsColor: .controlBackgroundColor).opacity(0.5) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    private var statusColor: Color {
        switch host.lastStatus {
        case .success:
            return Color(red: 0.2, green: 0.9, blue: 0.6)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        case nil:
            return Color.secondary.opacity(0.5)
        }
    }
}

// MARK: - Double Click Modifier

extension View {
    func onDoubleClick(perform action: @escaping () -> Void) -> some View {
        self.gesture(
            TapGesture(count: 2)
                .onEnded { _ in action() }
        )
    }
}
