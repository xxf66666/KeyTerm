//
//  IdentityListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import SwiftUI
import UniformTypeIdentifiers

struct IdentityListView: View {
    @State private var appState = AppState.shared
    @State private var identities: [Identity] = []
    @State private var showingFilePicker = false
    @State private var showingDeleteAlert = false
    @State private var identityToDelete: Identity?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            header

            Divider()

            // List
            if identities.isEmpty {
                emptyState
            } else {
                List(selection: Binding(
                    get: {
                        identities.first { $0.id == appState.selectedIdentityId }
                    },
                    set: { identity in
                        appState.selectedIdentityId = identity?.id
                    }
                )) {
                    ForEach(identities) { identity in
                        IdentityRowView(
                            identity: identity,
                            isSelected: identity.id == appState.selectedIdentityId
                        )
                        .tag(identity)
                        .contextMenu {
                            identityContextMenu(for: identity)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            handleFileSelection(result)
        }
        .alert("Delete Identity", isPresented: $showingDeleteAlert, presenting: identityToDelete) { identity in
            Button("Delete", role: .destructive) {
                deleteIdentity(identity)
            }
            Button("Cancel", role: .cancel) {}
        } message: { identity in
            Text("Are you sure you want to delete \"\(identity.keyDisplayName ?? "Unknown")\"?")
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
        .onAppear {
            loadIdentities()
        }
        .onReceive(NotificationCenter.default.publisher(for: .identitiesDidChange)) { _ in
            loadIdentities()
        }
    }

    // MARK: - Views

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("SSH Identities")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            Button {
                showingFilePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add Key")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan)
                    .shadow(color: Color.cyan.opacity(0.3), radius: 6, y: 2)
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.cyan.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "key.fill")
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
                Text("No SSH Keys")
                    .font(.system(size: 16, weight: .semibold))

                Text("Add private keys for SSH authentication")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button {
                showingFilePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add Private Key")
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func identityContextMenu(for identity: Identity) -> some View {
        if identity.type == .keyfile {
            Button {
                revalidateKeyfile(identity)
            } label: {
                Label("Revalidate", systemImage: "arrow.clockwise")
            }

            Divider()
        }

        Button(role: .destructive) {
            identityToDelete = identity
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Actions

    private func loadIdentities() {
        do {
            identities = try IdentityRepository.shared.getAll()
            // Clear selection if the selected identity no longer exists
            if let selectedId = appState.selectedIdentityId,
               !identities.contains(where: { $0.id == selectedId }) {
                appState.selectedIdentityId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load identities: \(error.localizedDescription)")
        }
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }

            // Start accessing the security-scoped resource
            guard url.startAccessingSecurityScopedResource() else {
                errorMessage = String(localized: "Failed to access the selected file")
                return
            }

            defer { url.stopAccessingSecurityScopedResource() }

            do {
                let identityId = UUID()
                let importedURL = try PrivateKeyStore.shared.importKey(
                    from: url,
                    identityId: identityId,
                    displayName: url.lastPathComponent
                )
                let bookmark = try BookmarkManager.shared.createBookmark(for: importedURL)

                // Create identity
                let identity = Identity(
                    id: identityId,
                    type: .keyfile,
                    keyPathBookmark: bookmark,
                    keyDisplayName: url.lastPathComponent,
                    keychainRef: nil
                )

                // Save
                try IdentityRepository.shared.save(identity)

                // Reload and select the new identity
                loadIdentities()
                appState.selectedIdentityId = identityId

            } catch {
                errorMessage = String(localized: "Failed to add identity: \(error.localizedDescription)")
            }

        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                errorMessage = String(localized: "Failed to select file: \(error.localizedDescription)")
            }
        }
    }

    private func deleteIdentity(_ identity: Identity) {
        do {
            // Unlink from all hosts first
            let linkedHosts = try HostRepository.shared.getByIdentity(identityId: identity.id)
            for var host in linkedHosts {
                host.identityId = nil
                try HostRepository.shared.save(host)
            }

            // Clear selection if deleting selected identity
            if appState.selectedIdentityId == identity.id {
                appState.selectedIdentityId = nil
            }

            // Delete
            try IdentityRepository.shared.delete(identity)

            // Reload
            loadIdentities()

        } catch {
            errorMessage = String(localized: "Failed to delete identity: \(error.localizedDescription)")
        }
    }

    private func revalidateKeyfile(_ identity: Identity) {
        let isValid = IdentityRepository.shared.validateKeyfile(for: identity)

        if isValid {
            errorMessage = String(localized: "Identity is valid and accessible")
        } else {
            errorMessage = String(localized: "Identity file is not accessible. Please select it again.")
        }
    }
}

// MARK: - Identity Row View

struct IdentityRowView: View {
    let identity: Identity
    var isSelected: Bool = false
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                // Display name
                Text(identity.keyDisplayName ?? "Unknown")
                    .font(.system(size: 13, weight: .medium))

                // Type and path
                HStack(spacing: 6) {
                    Text(typeLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    if let path = displayPath {
                        Text("•")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)

                        Text(path)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            // Validation status
            if identity.type == .keyfile {
                validationBadge
            }

            // Chevron indicator
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.cyan : Color.gray.opacity(0.4))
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

    private var iconName: String {
        switch identity.type {
        case .keyfile: return "key.fill"
        case .agent: return "network"
        case .password: return "lock.fill"
        }
    }

    private var iconColor: Color {
        switch identity.type {
        case .keyfile: return .cyan
        case .agent: return .green
        case .password: return .orange
        }
    }

    private var typeLabel: String {
        switch identity.type {
        case .keyfile: return String(localized: "Private Key")
        case .agent: return String(localized: "SSH Agent")
        case .password: return String(localized: "Password")
        }
    }

    private var displayPath: String? {
        guard identity.type == .keyfile,
              let bookmark = identity.keyPathBookmark else {
            return nil
        }

        return BookmarkManager.shared.filePath(from: bookmark)
    }

    private var validationBadge: some View {
        Group {
            if let bookmark = identity.keyPathBookmark,
               BookmarkManager.shared.validateBookmark(bookmark) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.green)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let identitiesDidChange = Notification.Name("identitiesDidChange")
}

#Preview {
    IdentityListView()
        .frame(width: 600, height: 400)
}
