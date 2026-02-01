//
//  IdentityDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

struct IdentityDetailView: View {
    let identityId: UUID
    var onDelete: (() -> Void)?

    @State private var identity: Identity?
    @State private var keyInfo: SSHKeyInfo?
    @State private var linkedHosts: [Host] = []
    @State private var isValid: Bool = true
    @State private var filePath: String?

    // Key content
    @State private var privateKeyContent: String?
    @State private var publicKeyContent: String?
    @State private var fingerprint: String?
    @State private var isLoadingPublicKey = false

    // Edit state
    @State private var isEditingName = false
    @State private var editedName = ""
    @State private var showDeleteAlert = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let identity = identity {
                detailContent(identity)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadData() }
        .onChange(of: identityId) { _, _ in loadData() }
        .alert("Delete Identity", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if linkedHosts.isEmpty {
                Text("Are you sure you want to delete \"\(identity?.keyDisplayName ?? "this key")\"? This cannot be undone.")
            } else {
                Text("This key is used by \(linkedHosts.count) host(s). Deleting will remove the key association from these hosts.\n\nAre you sure?")
            }
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private func detailContent(_ identity: Identity) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                // Header
                headerSection(identity)

                VStack(spacing: 20) {
                    // Key Info Card
                    if let keyInfo = keyInfo {
                        keyInfoCard(keyInfo)
                    }

                    // Private Key Content
                    if let content = privateKeyContent {
                        keyContentCard(
                            title: "Private Key",
                            icon: "lock.rectangle",
                            color: .cyan,
                            content: content
                        )
                    }

                    // Public Key
                    publicKeyCard()

                    // File Info Card
                    fileInfoCard(identity)

                    // Status Card
                    statusCard(identity)

                    // Linked Hosts
                    if !linkedHosts.isEmpty {
                        linkedHostsCard()
                    }

                    // Actions
                    actionsSection(identity)
                }
                .padding(24)
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }

    // MARK: - Header

    private func headerSection(_ identity: Identity) -> some View {
        VStack(spacing: 16) {
            // Icon
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [iconColor(for: identity).opacity(0.2), iconColor(for: identity).opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)

                Circle()
                    .stroke(iconColor(for: identity).opacity(0.3), lineWidth: 1.5)
                    .frame(width: 72, height: 72)

                Image(systemName: iconName(for: identity))
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(iconColor(for: identity))
            }

            // Name (editable)
            VStack(spacing: 6) {
                if isEditingName {
                    HStack(spacing: 8) {
                        TextField("Key Name", text: $editedName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 18, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                            .frame(maxWidth: 300)
                            .onSubmit { saveName() }

                        Button { saveName() } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)

                        Button { isEditingName = false } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(identity.keyDisplayName ?? "Unknown")
                            .font(.system(size: 18, weight: .semibold))

                        Button {
                            editedName = identity.keyDisplayName ?? ""
                            isEditingName = true
                        } label: {
                            Image(systemName: "pencil.circle")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Type badge
                Text(typeLabel(for: identity))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(iconColor(for: identity))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(iconColor(for: identity).opacity(0.12))
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Key Info Card

    private func keyInfoCard(_ info: SSHKeyInfo) -> some View {
        DetailCard(title: "Key Information", icon: "key.viewfinder", color: .cyan) {
            VStack(spacing: 0) {
                DetailRow(label: "Type", value: info.keyType, icon: "tag")
                Divider().padding(.leading, 36)
                DetailRow(label: "Format", value: info.format, icon: "doc.text")
                Divider().padding(.leading, 36)
                DetailRow(label: "Encrypted", value: info.isEncrypted ? "Yes" : "No",
                         icon: info.isEncrypted ? "lock.fill" : "lock.open",
                         valueColor: info.isEncrypted ? .orange : .secondary)
                Divider().padding(.leading, 36)
                DetailRow(label: "File Size", value: SSHKeyParser.formatFileSize(info.fileSize), icon: "doc")
                if let fp = fingerprint {
                    Divider().padding(.leading, 36)
                    DetailRow(label: "Fingerprint", value: fp, icon: "hand.point.up.braille")
                }
                if let modDate = info.modificationDate {
                    Divider().padding(.leading, 36)
                    DetailRow(label: "Modified", value: modDate.formatted(.dateTime.year().month().day().hour().minute()), icon: "clock")
                }
            }
        }
    }

    // MARK: - Key Content Card (Private Key / Public Key)

    private func keyContentCard(title: String, icon: String, color: Color, content: String) -> some View {
        DetailCard(title: title, icon: icon, color: color) {
            VStack(alignment: .leading, spacing: 0) {
                Text(content)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(12)
                    .truncationMode(.tail)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                // Copy button
                HStack {
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(content, forType: .string)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                            Text("Copy")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(color)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    // MARK: - Public Key Card

    @ViewBuilder
    private func publicKeyCard() -> some View {
        if isLoadingPublicKey {
            DetailCard(title: "Public Key", icon: "lock.open", color: .green) {
                HStack {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text("Deriving public key...")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        } else if let pubKey = publicKeyContent {
            keyContentCard(
                title: "Public Key",
                icon: "lock.open",
                color: .green,
                content: pubKey
            )
        } else {
            DetailCard(title: "Public Key", icon: "lock.open", color: .secondary) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("Unavailable (key may be encrypted or inaccessible)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        }
    }

    // MARK: - File Info Card

    private func fileInfoCard(_ identity: Identity) -> some View {
        DetailCard(title: "File", icon: "folder", color: .blue) {
            VStack(spacing: 0) {
                if let path = filePath {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 20)

                        Text(path)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)

                        Spacer()

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(path, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy Path")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                } else {
                    HStack {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(.orange)
                        Text("Path unavailable")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Status Card

    private func statusCard(_ identity: Identity) -> some View {
        DetailCard(title: "Status", icon: "checkmark.shield", color: isValid ? .green : .orange) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(isValid ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .frame(width: 36, height: 36)

                    Image(systemName: isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(isValid ? .green : .orange)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(isValid ? "Valid" : "Inaccessible")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isValid ? .green : .orange)

                    Text(isValid ? "Key file is accessible and ready to use" : "Key file cannot be accessed. Try re-importing.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Linked Hosts

    private func linkedHostsCard() -> some View {
        DetailCard(title: "Used by Hosts (\(linkedHosts.count))", icon: "server.rack", color: .green) {
            VStack(spacing: 0) {
                ForEach(Array(linkedHosts.enumerated()), id: \.element.id) { index, host in
                    HStack(spacing: 10) {
                        Image(systemName: host.iconName ?? "desktopcomputer")
                            .font(.system(size: 12))
                            .foregroundStyle(.green)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(host.displayName)
                                .font(.system(size: 13, weight: .medium))

                            Text(host.connectionString)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if index < linkedHosts.count - 1 {
                        Divider().padding(.leading, 44)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func actionsSection(_ identity: Identity) -> some View {
        HStack(spacing: 12) {
            if identity.type == .keyfile {
                Button {
                    revalidate()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("Revalidate")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan.opacity(0.1))
                )
            }

            Spacer()

            Button {
                showDeleteAlert = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("Delete")
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.red.opacity(0.1))
            )
        }
        .padding(.top, 8)
    }

    // MARK: - Data Loading

    private func loadData() {
        guard let loaded = try? IdentityRepository.shared.get(id: identityId) else {
            return
        }
        identity = loaded

        // Reset content
        privateKeyContent = nil
        publicKeyContent = nil
        fingerprint = nil

        // Resolve file path & parse key
        if let bookmark = loaded.keyPathBookmark {
            filePath = BookmarkManager.shared.filePath(from: bookmark)
            isValid = BookmarkManager.shared.validateBookmark(bookmark)
            keyInfo = SSHKeyParser.parse(bookmark: bookmark)
            privateKeyContent = SSHKeyParser.readKeyContent(bookmark: bookmark)
            fingerprint = SSHKeyParser.fingerprint(bookmark: bookmark)

            // Derive public key in background
            isLoadingPublicKey = true
            DispatchQueue.global(qos: .userInitiated).async {
                let pubKey = SSHKeyParser.derivePublicKey(bookmark: bookmark)
                DispatchQueue.main.async {
                    publicKeyContent = pubKey
                    isLoadingPublicKey = false
                }
            }
        }

        // Load linked hosts
        linkedHosts = (try? HostRepository.shared.getByIdentity(identityId: identityId)) ?? []
    }

    private func saveName() {
        guard var updated = identity else { return }
        let trimmed = editedName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        updated.keyDisplayName = trimmed
        do {
            try IdentityRepository.shared.update(updated)
            identity = updated
            isEditingName = false
        } catch {
            errorMessage = String(localized: "Failed to update name: \(error.localizedDescription)")
        }
    }

    private func revalidate() {
        guard let identity = identity else { return }
        isValid = IdentityRepository.shared.validateKeyfile(for: identity)
        if let bookmark = identity.keyPathBookmark {
            keyInfo = SSHKeyParser.parse(bookmark: bookmark)
            privateKeyContent = SSHKeyParser.readKeyContent(bookmark: bookmark)
            fingerprint = SSHKeyParser.fingerprint(bookmark: bookmark)

            isLoadingPublicKey = true
            DispatchQueue.global(qos: .userInitiated).async {
                let pubKey = SSHKeyParser.derivePublicKey(bookmark: bookmark)
                DispatchQueue.main.async {
                    publicKeyContent = pubKey
                    isLoadingPublicKey = false
                }
            }
        }
    }

    private func performDelete() {
        guard let identity = identity else { return }
        do {
            // Unlink from all hosts first
            for var host in linkedHosts {
                host.identityId = nil
                try HostRepository.shared.save(host)
            }
            // Delete the identity
            try IdentityRepository.shared.delete(identity)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func iconName(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return "key.fill"
        case .agent: return "network"
        case .password: return "lock.fill"
        }
    }

    private func iconColor(for identity: Identity) -> Color {
        switch identity.type {
        case .keyfile: return .cyan
        case .agent: return .green
        case .password: return .orange
        }
    }

    private func typeLabel(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return String(localized: "Private Key")
        case .agent: return String(localized: "SSH Agent")
        case .password: return String(localized: "Password")
        }
    }
}

// MARK: - Detail Card

struct DetailCard<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Card Header
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(color)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))

            Divider()

            content()
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - Detail Row

struct DetailRow: View {
    let label: String
    let value: String
    var icon: String = ""
    var valueColor: Color = .primary

    var body: some View {
        HStack(spacing: 10) {
            if !icon.isEmpty {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
            }

            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(valueColor)
                .textSelection(.enabled)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Empty Selection Placeholder

struct IdentityEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan.opacity(0.4), Color.cyan.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Select a key to view details")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
