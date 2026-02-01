//
//  HostEditorView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

/// View for creating or editing a host
struct HostEditorView: View {
    /// The host being edited (nil for new host)
    let host: Host?

    /// Available tags for selection
    var availableTags: [HostTag] = []

    /// Callback when host is saved
    let onSave: (Host?) -> Void

    @Environment(\.dismiss) private var dismiss

    // Form fields
    @State private var alias: String = ""
    @State private var hostname: String = ""
    @State private var user: String = ""
    @State private var port: String = "22"
    @State private var notes: String = ""
    @State private var selectedTags: Set<String> = []
    @State private var isFavorite: Bool = false

    // Icon
    @State private var selectedIcon: String?
    @State private var showingIconPicker = false

    // Authentication
    @State private var selectedIdentityId: UUID?
    @State private var identities: [Identity] = []
    @State private var showingIdentityManager = false
    @State private var password: String = ""
    @State private var hasExistingPassword = false

    // Advanced options
    @State private var showAdvanced = false
    @State private var proxyJump: String = ""
    @State private var extraOptions: String = ""

    // Validation
    @State private var hostnameError: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            header

            Divider()

            // Form
            Form {
                // Basic section
                Section {
                    LabeledContent {
                        Button {
                            showingIconPicker = true
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                        .frame(width: 40, height: 40)

                                    HostIconView(iconName: selectedIcon, size: 22)
                                        .foregroundStyle(selectedIcon != nil ? .cyan : .secondary)
                                }
                                Text(selectedIcon != nil ? "Change" : "Select")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    } label: {
                        Text("Icon")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        TextField("", text: $alias, prompt: Text("My Server").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Alias")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("", text: $hostname, prompt: Text("example.com or 192.168.1.1").foregroundStyle(.tertiary))
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(hostnameError != nil ? Color.red.opacity(0.5) : Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                )
                                .onChange(of: hostname) { _, _ in
                                    validateHostname()
                                }

                            if let error = hostnameError {
                                Text(error)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Hostname")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("*")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.red.opacity(0.7))
                        }
                    }

                    LabeledContent {
                        TextField("", text: $user, prompt: Text("root").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Username")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        TextField("", text: $port, prompt: Text("22").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                            .frame(width: 100)
                    } label: {
                        Text("Port")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Connection")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                // Authentication section
                Section {
                    LabeledContent {
                        Picker("", selection: $selectedIdentityId) {
                            Text("None (password auth)")
                                .tag(nil as UUID?)

                            ForEach(identities) { identity in
                                HStack {
                                    Image(systemName: identityIcon(for: identity))
                                        .foregroundStyle(identityColor(for: identity))
                                    Text(identity.keyDisplayName ?? "Unknown")
                                }
                                .tag(identity.id as UUID?)
                            }
                        }
                        .pickerStyle(.menu)
                    } label: {
                        Text("Identity")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        HStack(spacing: 8) {
                            SecureField("", text: $password, prompt: Text(hasExistingPassword ? "••••••••" : "Optional").foregroundStyle(.tertiary))
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                )

                            if hasExistingPassword && password.isEmpty {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.green)
                                    .help("Password saved in Keychain")
                            }
                        }
                    } label: {
                        Text("Password")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        showingIdentityManager = true
                    } label: {
                        HStack {
                            Image(systemName: "key.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.cyan)
                            Text("Manage Identities...")
                                .font(.system(size: 12))
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("Authentication")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                } footer: {
                    if selectedIdentityId != nil {
                        Text("Key and password can be configured together. SSH will try the key first.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }

                Section {
                    if availableTags.isEmpty {
                        LabeledContent {
                            Text("No tags available")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        } label: {
                            Text("Tags")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        LabeledContent {
                            FlowLayout(spacing: 6) {
                                ForEach(availableTags) { tag in
                                    TagToggleChip(
                                        tag: tag,
                                        isSelected: selectedTags.contains(tag.name),
                                        onToggle: {
                                            if selectedTags.contains(tag.name) {
                                                selectedTags.remove(tag.name)
                                            } else {
                                                selectedTags.insert(tag.name)
                                            }
                                        }
                                    )
                                }
                            }
                        } label: {
                            Text("Tags")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $isFavorite) {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.yellow)
                            Text("Favorite")
                                .font(.system(size: 13))
                        }
                    }
                    .toggleStyle(.checkbox)

                    LabeledContent {
                        TextEditor(text: $notes)
                            .font(.system(size: 12))
                            .frame(height: 60)
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Notes")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Organization")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                // Advanced section
                DisclosureGroup(isExpanded: $showAdvanced) {
                    LabeledContent {
                        TextField("", text: $proxyJump, prompt: Text("bastion.example.com").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("ProxyJump")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        TextField("", text: $extraOptions, prompt: Text("-o StrictHostKeyChecking=no").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Extra Options")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.cyan.opacity(0.7))
                        Text("Advanced Options")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()

            // Footer buttons
            footer
        }
        .frame(width: 500, height: 600)
        .popover(isPresented: $showingIconPicker) {
            HostIconPicker(selectedIcon: $selectedIcon)
        }
        .sheet(isPresented: $showingIdentityManager) {
            IdentityListView()
                .frame(width: 600, height: 500)
                .onDisappear {
                    loadIdentities()
                }
        }
        .onAppear {
            loadHost()
            loadIdentities()
        }
    }

    // MARK: - Helper Methods

    private func identityIcon(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return "key.fill"
        case .agent: return "network"
        case .password: return "lock.fill"
        }
    }

    private func identityColor(for identity: Identity) -> Color {
        switch identity.type {
        case .keyfile: return .cyan
        case .agent: return .green
        case .password: return .orange
        }
    }

    private func loadIdentities() {
        do {
            identities = try IdentityRepository.shared.getAll()
        } catch {
            print("Failed to load identities: \(error)")
        }
    }

    // MARK: - Views

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: host == nil ? "plus.circle.fill" : "pencil.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            Text(host == nil ? "New Host" : "Edit Host")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .symbolEffect(.bounce, value: false)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if host != nil {
                Button {
                    onSave(nil)
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                        Text("Delete")
                            .font(.system(size: 13, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.red.opacity(0.1))
                )
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("Cancel")
                    .font(.system(size: 13, weight: .medium))
                    .frame(minWidth: 70)
            }
            .keyboardShortcut(.cancelAction)
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            Button {
                save()
            } label: {
                Text("Save")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(minWidth: 70)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!isValid)
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isValid ? Color.cyan : Color.gray.opacity(0.3))
            )
            .foregroundStyle(isValid ? .white : .secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    // MARK: - Validation

    private var isValid: Bool {
        !hostname.trimmingCharacters(in: .whitespaces).isEmpty && hostnameError == nil
    }

    private func validateHostname() {
        let trimmed = hostname.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            hostnameError = nil
            return
        }

        // Basic validation: alphanumeric, dots, hyphens, or IP format
        let hostnamePattern = #"^[a-zA-Z0-9]([a-zA-Z0-9\-\.]*[a-zA-Z0-9])?$"#
        let ipPattern = #"^(\d{1,3}\.){3}\d{1,3}$"#

        if trimmed.range(of: hostnamePattern, options: .regularExpression) != nil ||
           trimmed.range(of: ipPattern, options: .regularExpression) != nil {
            hostnameError = nil
        } else {
            hostnameError = String(localized: "Invalid hostname format")
        }
    }

    // MARK: - Actions

    private func loadHost() {
        guard let host = host else { return }

        alias = host.alias
        hostname = host.hostname
        user = host.user ?? ""
        port = String(host.port)
        notes = host.notes ?? ""
        selectedTags = Set(host.tags)
        isFavorite = host.isFavorite
        proxyJump = host.proxyJump ?? ""
        extraOptions = host.extraOptions ?? ""
        selectedIdentityId = host.identityId
        selectedIcon = host.iconName

        // Check Keychain for existing password
        hasExistingPassword = KeychainManager.shared.getPassword(for: host) != nil
    }

    private func save() {
        guard isValid else { return }

        let parsedPort = Int(port) ?? 22
        let parsedTags = Array(selectedTags).sorted()

        let savedHost = Host(
            id: host?.id ?? UUID(),
            alias: alias.trimmingCharacters(in: .whitespaces),
            hostname: hostname.trimmingCharacters(in: .whitespaces),
            user: user.isEmpty ? nil : user.trimmingCharacters(in: .whitespaces),
            port: parsedPort,
            groupId: host?.groupId,
            tags: parsedTags,
            notes: notes.isEmpty ? nil : notes,
            isFavorite: isFavorite,
            proxyJump: proxyJump.isEmpty ? nil : proxyJump.trimmingCharacters(in: .whitespaces),
            identityId: selectedIdentityId,
            extraOptions: extraOptions.isEmpty ? nil : extraOptions.trimmingCharacters(in: .whitespaces),
            iconName: selectedIcon,
            createdAt: host?.createdAt ?? Date(),
            updatedAt: Date(),
            lastConnectedAt: host?.lastConnectedAt,
            lastStatus: host?.lastStatus
        )

        // Save password to Keychain if provided
        if !password.isEmpty {
            try? KeychainManager.shared.savePassword(password, for: savedHost)
        }

        onSave(savedHost)
        dismiss()
    }
}

// MARK: - Tag Toggle Chip

struct TagToggleChip: View {
    let tag: HostTag
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                    .frame(width: 8, height: 8)
                Text(tag.name)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? (tag.colorHex.flatMap { Color(hex: $0) } ?? .gray).opacity(0.2) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? (tag.colorHex.flatMap { Color(hex: $0) } ?? .gray) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x, y: bounds.minY + result.positions[index].y), proposal: .unspecified)
        }
    }

    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []

        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var rowHeight: CGFloat = 0

            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)

                if x + size.width > maxWidth && x > 0 {
                    x = 0
                    y += rowHeight + spacing
                    rowHeight = 0
                }

                positions.append(CGPoint(x: x, y: y))
                rowHeight = max(rowHeight, size.height)
                x += size.width + spacing
                self.size.width = max(self.size.width, x - spacing)
            }

            self.size.height = y + rowHeight
        }
    }
}

#Preview {
    HostEditorView(host: nil) { _ in }
}
