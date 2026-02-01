//
//  HostListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

/// Filter type for host list
enum HostFilter: Hashable {
    case all
    case favorites
    case tag(String)
}

/// View displaying a list of hosts with filters
struct HostListView: View {
    let section: SidebarSection
    @State private var appState = AppState.shared
    @State private var allHosts: [Host] = []
    @State private var availableTags: [HostTag] = []
    @State private var searchText = ""
    @State private var selectedFilter: HostFilter = .all
    @State private var selectedHost: Host?
    @State private var editingHost: Host?
    @State private var showingNewHost = false
    @State private var showingDeleteAlert = false
    @State private var hostToDelete: Host?
    @State private var showingTagManager = false

    var body: some View {
        VStack(spacing: 0) {
            // Search bar + add button
            searchBar

            Divider()

            // Filter bar
            filterBar

            Divider()

            // Host list
            if filteredHosts.isEmpty {
                emptyState
            } else {
                List(selection: $selectedHost) {
                    ForEach(filteredHosts) { host in
                        HostRowView(host: host, onEdit: {
                            editingHost = host
                        })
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
        .sheet(item: $editingHost) { host in
            HostEditorView(host: host, availableTags: availableTags) { savedHost in
                if let saved = savedHost {
                    try? HostRepository.shared.save(saved)
                    loadHosts()
                }
            }
        }
        .sheet(isPresented: $showingNewHost) {
            HostEditorView(host: nil, availableTags: availableTags) { savedHost in
                if let saved = savedHost {
                    try? HostRepository.shared.save(saved)
                    loadHosts()
                }
            }
        }
        .sheet(isPresented: $showingTagManager) {
            TagManagerView(tags: $availableTags)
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
            loadTags()
        }
        .onChange(of: section) { _, _ in
            loadHosts()
        }
        .onChange(of: selectedHost) { _, newHost in
            if let host = newHost {
                connectToHost(host)
                selectedHost = nil
            }
        }
    }

    // MARK: - Views

    private var searchBar: some View {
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

            Divider()
                .frame(height: 16)

            Button {
                editingHost = nil
                showingNewHost = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.cyan)
            }
            .buttonStyle(.plain)
            .help("Add Host")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            // Quick filters
            FilterChip(
                title: String(localized: "All"),
                icon: "square.grid.2x2",
                isSelected: selectedFilter == .all
            ) {
                selectedFilter = .all
            }

            FilterChip(
                title: String(localized: "Favorites"),
                icon: "star.fill",
                isSelected: selectedFilter == .favorites,
                accentColor: .yellow
            ) {
                selectedFilter = .favorites
            }

            Divider()
                .frame(height: 16)

            // Tag dropdown
            Menu {
                Button {
                    selectedFilter = .all
                } label: {
                    HStack {
                        Text("All Tags")
                        if case .all = selectedFilter {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !availableTags.isEmpty {
                    Divider()

                    ForEach(availableTags) { tag in
                        Button {
                            selectedFilter = .tag(tag.name)
                        } label: {
                            HStack {
                                Circle()
                                    .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                                    .frame(width: 8, height: 8)
                                Text(tag.name)
                                if case .tag(let name) = selectedFilter, name == tag.name {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                Divider()

                Button {
                    showingTagManager = true
                } label: {
                    Label("Manage Tags...", systemImage: "gear")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 10))
                    Text(selectedTagLabel)
                        .font(.system(size: 11))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isTagSelected ? selectedTagColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isTagSelected ? selectedTagColor.opacity(0.5) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(isTagSelected ? selectedTagColor : .secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
    }

    private var selectedTagLabel: String {
        if case .tag(let name) = selectedFilter {
            return name
        }
        return String(localized: "Tags")
    }

    private var isTagSelected: Bool {
        if case .tag = selectedFilter {
            return true
        }
        return false
    }

    private var selectedTagColor: Color {
        if case .tag(let name) = selectedFilter,
           let tag = availableTags.first(where: { $0.name == name }),
           let hex = tag.colorHex {
            return Color(hex: hex) ?? .cyan
        }
        return .cyan
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.cyan.opacity(0.2), lineWidth: 2)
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

            if selectedFilter == .all && searchText.isEmpty {
                Button {
                    showingNewHost = true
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

    // MARK: - Computed Properties

    private var sectionTitle: String {
        switch section {
        case .group:
            return String(localized: "Group")
        case .allHosts:
            return String(localized: "All Hosts")
        case .keys:
            return String(localized: "SSH Keys")
        case .snippets:
            return String(localized: "Snippets")
        case .recordings:
            return String(localized: "Recordings")
        case .sftp:
            return String(localized: "SFTP")
        }
    }

    private var filteredHosts: [Host] {
        var result = allHosts

        // Apply filter
        switch selectedFilter {
        case .all:
            break
        case .favorites:
            result = result.filter { $0.isFavorite }
        case .tag(let tagName):
            result = result.filter { $0.tags.contains(tagName) }
        }

        // Apply search
        if !searchText.isEmpty {
            let keyword = searchText.lowercased()
            result = result.filter { host in
                host.alias.lowercased().contains(keyword) ||
                host.hostname.lowercased().contains(keyword) ||
                (host.user?.lowercased().contains(keyword) ?? false) ||
                host.tags.contains { $0.lowercased().contains(keyword) } ||
                (host.notes?.lowercased().contains(keyword) ?? false) ||
                String(host.port).contains(keyword)
            }
        }

        return result
    }

    private var emptyStateIcon: String {
        switch selectedFilter {
        case .all: return "server.rack"
        case .favorites: return "star"
        case .tag: return "tag"
        }
    }

    private var emptyStateTitle: String {
        if !searchText.isEmpty {
            return String(localized: "No Results")
        }
        switch selectedFilter {
        case .all: return String(localized: "No Hosts")
        case .favorites: return String(localized: "No Favorites")
        case .tag(let name): return String(localized: "No \(name) Hosts")
        }
    }

    private var emptyStateMessage: String {
        if !searchText.isEmpty {
            return String(localized: "Try a different search term")
        }
        switch selectedFilter {
        case .all: return String(localized: "Add your first host to get started")
        case .favorites: return String(localized: "Star hosts to add them to favorites")
        case .tag: return String(localized: "No hosts have this tag")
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
            case .group(let id):
                allHosts = try HostRepository.shared.getByGroup(groupId: id)
            case .allHosts:
                allHosts = try HostRepository.shared.getAll()
            case .keys:
                allHosts = []
            case .snippets:
                allHosts = []
            case .recordings:
                allHosts = []
            case .sftp:
                allHosts = []
            }
        } catch {
            print("Failed to load hosts: \(error)")
            allHosts = []
        }
    }

    private func loadTags() {
        do {
            availableTags = try HostTagRepository.shared.getAll()
        } catch {
            print("Failed to load tags: \(error)")
            availableTags = []
        }
    }

    private func connectToHost(_ host: Host) {
        if let index = appState.sessions.firstIndex(where: { $0.host.id == host.id }) {
            appState.selectedSessionIndex = index
            return
        }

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

// MARK: - Filter Chip

struct FilterChip: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    var accentColor: Color = .cyan
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 9))
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? accentColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(isSelected ? accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tag Manager View

struct TagManagerView: View {
    @Binding var tags: [HostTag]
    @Environment(\.dismiss) private var dismiss
    @State private var newTagName = ""
    @State private var selectedColor = "#22C55E"

    private let colorOptions = [
        "#EF4444", // Red
        "#F59E0B", // Amber
        "#22C55E", // Green
        "#3B82F6", // Blue
        "#8B5CF6", // Purple
        "#EC4899", // Pink
        "#6B7280", // Gray
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Manage Tags")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.cyan)
            }
            .padding()

            Divider()

            // Add new tag
            VStack(alignment: .leading, spacing: 12) {
                Text("ADD NEW TAG")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                HStack(spacing: 10) {
                    // Color picker
                    HStack(spacing: 4) {
                        ForEach(colorOptions, id: \.self) { color in
                            Circle()
                                .fill(Color(hex: color) ?? .gray)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .strokeBorder(selectedColor == color ? Color.white : Color.clear, lineWidth: 2)
                                )
                                .onTapGesture {
                                    selectedColor = color
                                }
                        }
                    }

                    TextField("Tag name", text: $newTagName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )

                    Button {
                        addTag()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.cyan)
                    }
                    .buttonStyle(.plain)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding()

            Divider()

            // Existing tags
            if tags.isEmpty {
                VStack(spacing: 8) {
                    Text("No Tags")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Add tags to organize your hosts")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(tags) { tag in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                                .frame(width: 12, height: 12)

                            Text(tag.name)
                                .font(.system(size: 13))

                            Spacer()

                            Button {
                                deleteTag(tag)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 400, height: 400)
    }

    private func addTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }

        do {
            let order = try HostTagRepository.shared.nextOrder()
            let tag = HostTag(name: name, colorHex: selectedColor, order: order)
            try HostTagRepository.shared.save(tag)
            tags = try HostTagRepository.shared.getAll()
            newTagName = ""
        } catch {
            print("Failed to add tag: \(error)")
        }
    }

    private func deleteTag(_ tag: HostTag) {
        do {
            try HostTagRepository.shared.delete(tag)
            tags = try HostTagRepository.shared.getAll()
        } catch {
            print("Failed to delete tag: \(error)")
        }
    }
}

// MARK: - Host Row View

struct HostRowView: View {
    let host: Host
    var onEdit: (() -> Void)?
    @State private var isHovering = false

    private var isAssetIcon: Bool {
        host.iconName?.hasPrefix("asset:") == true
    }

    var body: some View {
        HStack(spacing: 12) {
            // Host icon with status badge
            ZStack(alignment: .bottomTrailing) {
                if isAssetIcon {
                    HostIconView(iconName: host.iconName, size: 28)
                        .frame(width: 34, height: 34)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .frame(width: 34, height: 34)

                        HostIconView(iconName: host.iconName, size: 20)
                            .foregroundStyle(.primary.opacity(0.7))
                    }
                }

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

            // Hover edit button
            if isHovering {
                Button {
                    onEdit?()
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.cyan.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("Edit Host")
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

// MARK: - Color Extension

extension Color {
    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }

        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0

        self.init(red: r, green: g, blue: b)
    }
}
