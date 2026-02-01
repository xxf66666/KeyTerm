//
//  SnippetDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

struct SnippetDetailView: View {
    let snippetId: UUID
    var onDelete: (() -> Void)?
    var onSaved: (() -> Void)?

    @State private var snippet: Snippet?

    // Editable fields
    @State private var title = ""
    @State private var snippetBody = ""
    @State private var folder = ""
    @State private var tagsInput = ""

    // UI state
    @State private var hasChanges = false
    @State private var showDeleteAlert = false
    @State private var showSavedToast = false
    @State private var errorMessage: String?
    @State private var copiedPreview = false

    var body: some View {
        Group {
            if snippet != nil {
                editorContent
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadSnippet() }
        .onChange(of: snippetId) { _, _ in loadSnippet() }
        .alert("Delete Snippet", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete \"\(snippet?.title ?? "this snippet")\"?")
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - Editor Content

    private var editorContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    // Header
                    headerSection

                    VStack(spacing: 16) {
                        // Title Card
                        titleCard

                        // Command Card
                        commandCard

                        // Terminal Preview
                        if !snippetBody.trimmingCharacters(in: .whitespaces).isEmpty {
                            previewCard
                        }

                        // Organization Card
                        organizationCard

                        // Meta Info Card
                        if let snippet = snippet {
                            metaInfoCard(snippet)
                        }
                    }
                    .padding(24)
                }
            }

            Divider()

            // Bottom bar
            bottomBar
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
        .onChange(of: title) { _, _ in hasChanges = true }
        .onChange(of: snippetBody) { _, _ in hasChanges = true }
        .onChange(of: folder) { _, _ in hasChanges = true }
        .onChange(of: tagsInput) { _, _ in hasChanges = true }
    }

    // MARK: - Header Section

    private var headerSection: some View {
        VStack(spacing: 16) {
            // Icon
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.2), Color.purple.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)

                Circle()
                    .stroke(Color.purple.opacity(0.3), lineWidth: 1.5)
                    .frame(width: 72, height: 72)

                Image(systemName: "terminal")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(spacing: 6) {
                // Title inline
                HStack(spacing: 8) {
                    Text(title.isEmpty ? "Untitled Snippet" : title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(title.isEmpty ? .secondary : .primary)

                    if hasChanges {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .help("Unsaved changes")
                    }

                    if showSavedToast {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                            Text("Saved")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                    }
                }

                // Snippet type badge
                Text("Command Snippet")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.purple)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.purple.opacity(0.12))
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

    // MARK: - Title Card

    private var titleCard: some View {
        DetailCard(title: "Title", icon: "character.cursor.ibeam", color: .purple) {
            TextField("e.g., Restart Nginx, Deploy App, Check Logs", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
        }
    }

    // MARK: - Command Card

    private var commandCard: some View {
        DetailCard(title: "Command", icon: "chevron.left.forwardslash.chevron.right", color: .purple) {
            VStack(spacing: 0) {
                // Toolbar
                HStack(spacing: 8) {
                    // Variable chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(variableOptions, id: \.variable) { opt in
                                Button {
                                    insertVariable(opt.variable)
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(opt.variable)
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    }
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(Color.purple.opacity(0.1))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(opt.description)
                            }
                        }
                    }

                    Spacer()

                    variableMenu
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))

                Divider()

                // Editor area
                ZStack(alignment: .topLeading) {
                    if snippetBody.isEmpty {
                        Text("Enter your command here...\ne.g., sudo systemctl restart nginx")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.quaternary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $snippetBody)
                        .font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(minHeight: 120)
                }

                // Hint bar
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("Use {{variable}} syntax for dynamic values. Multi-line commands supported.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text("\(snippetBody.count) chars")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.quaternary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
            }
        }
    }

    // MARK: - Preview Card

    private var previewCard: some View {
        DetailCard(title: "Terminal Preview", icon: "play.display", color: .green) {
            VStack(spacing: 0) {
                // Fake terminal header
                HStack(spacing: 6) {
                    Circle().fill(Color.red.opacity(0.8)).frame(width: 8, height: 8)
                    Circle().fill(Color.orange.opacity(0.8)).frame(width: 8, height: 8)
                    Circle().fill(Color.green.opacity(0.8)).frame(width: 8, height: 8)

                    Spacer()

                    Text("preview")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.3))

                    Spacer()

                    // Copy button
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippetBody, forType: .string)
                        copiedPreview = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedPreview = false
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copiedPreview ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9))
                            Text(copiedPreview ? "Copied" : "Copy")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(copiedPreview ? .green : Color.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(red: 0.12, green: 0.12, blue: 0.14))

                // Terminal content
                HStack(alignment: .top, spacing: 0) {
                    // Line numbers
                    let lines = snippetBody.components(separatedBy: .newlines)
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, _ in
                            Text("\(index + 1)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.2))
                                .frame(height: 20)
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .padding(.vertical, 10)

                    // Separator
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 1)
                        .padding(.vertical, 6)

                    // Command text with prompt
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            HStack(spacing: 0) {
                                if index == 0 {
                                    Text("$ ")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.green.opacity(0.7))
                                } else if !line.isEmpty {
                                    Text("> ")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Color.white.opacity(0.3))
                                }
                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(highlightedColor(for: line))
                            }
                            .frame(height: 20, alignment: .leading)
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.vertical, 10)

                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.08, green: 0.08, blue: 0.1))
            }
        }
    }

    // MARK: - Organization Card

    private var organizationCard: some View {
        DetailCard(title: "Organization", icon: "folder.badge.gearshape", color: .blue) {
            VStack(spacing: 0) {
                // Folder row
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    Text("Folder")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)

                    TextField("e.g., Docker, System, Deploy", text: $folder)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 44)

                // Tags row
                HStack(spacing: 10) {
                    Image(systemName: "tag")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    Text("Tags")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)

                    TextField("Comma separated: nginx, restart, server", text: $tagsInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                // Tag preview
                if !parsedTags.isEmpty {
                    Divider()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(parsedTags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.purple)
                                        .frame(width: 4, height: 4)
                                    Text(tag)
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(.purple)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(Color.purple.opacity(0.1))
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    // MARK: - Meta Info Card

    private func metaInfoCard(_ snippet: Snippet) -> some View {
        DetailCard(title: "Info", icon: "clock", color: .secondary) {
            VStack(spacing: 0) {
                DetailRow(
                    label: "Created",
                    value: snippet.createdAt.formatted(.dateTime.year().month().day().hour().minute()),
                    icon: "calendar"
                )
                Divider().padding(.leading, 44)
                DetailRow(
                    label: "Updated",
                    value: snippet.updatedAt.formatted(.dateTime.year().month().day().hour().minute()),
                    icon: "pencil.circle"
                )
                if let lastUsed = snippet.lastUsedAt {
                    Divider().padding(.leading, 44)
                    DetailRow(
                        label: "Last Used",
                        value: lastUsed.formatted(.dateTime.year().month().day().hour().minute()),
                        icon: "paperplane"
                    )
                }
            }
        }
    }

    // MARK: - Variable Menu

    private var variableMenu: some View {
        Menu {
            Section("Connection Variables") {
                Button("{{host}} - Host alias") { insertVariable("{{host}}") }
                Button("{{hostname}} - Hostname") { insertVariable("{{hostname}}") }
                Button("{{user}} - Username") { insertVariable("{{user}}") }
                Button("{{port}} - Port") { insertVariable("{{port}}") }
            }
            Section("Date & Time") {
                Button("{{date}} - Current date") { insertVariable("{{date}}") }
                Button("{{time}} - Current time") { insertVariable("{{time}}") }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces")
                    .font(.system(size: 10))
                Text("More")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.purple)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.purple.opacity(0.1))
            )
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            // Send to Terminal
            Button {
                sendToTerminal()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11))
                    Text("Send to Terminal")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        LinearGradient(
                            colors: [Color.purple, Color.purple.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.purple.opacity(0.2), radius: 4, y: 2)
            )

            // Duplicate
            Button {
                duplicateSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 11))
                    Text("Duplicate")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            Spacer()

            // Delete
            Button {
                showDeleteAlert = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.red.opacity(0.8))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.red.opacity(0.08))
            )
            .help("Delete Snippet")

            // Save
            Button {
                saveSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: hasChanges ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text("Save")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(canSave ? Color.green : Color.gray.opacity(0.3))
            )
            .keyboardShortcut("s", modifiers: [.command])
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Helpers

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !snippetBody.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var parsedTags: [String] {
        tagsInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private struct VariableOption {
        let variable: String
        let description: String
    }

    private var variableOptions: [VariableOption] {
        [
            VariableOption(variable: "{{host}}", description: "Host alias"),
            VariableOption(variable: "{{hostname}}", description: "Hostname"),
            VariableOption(variable: "{{user}}", description: "Username"),
            VariableOption(variable: "{{port}}", description: "Port number"),
        ]
    }

    /// Basic syntax-like color highlighting for preview
    private func highlightedColor(for line: String) -> Color {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") {
            return Color.white.opacity(0.3) // Comment
        }
        if trimmed.hasPrefix("sudo") {
            return Color(red: 1.0, green: 0.55, blue: 0.55) // sudo in soft red
        }
        if trimmed.contains("{{") {
            return Color(red: 0.6, green: 0.8, blue: 1.0) // Variables in light blue
        }
        return Color(red: 0.75, green: 0.95, blue: 0.65) // Default green
    }

    // MARK: - Actions

    private func loadSnippet() {
        guard let loaded = try? SnippetRepository.shared.get(id: snippetId) else { return }
        snippet = loaded
        title = loaded.title
        snippetBody = loaded.body
        folder = loaded.folder ?? ""
        tagsInput = loaded.tags.joined(separator: ", ")
        hasChanges = false
    }

    private func insertVariable(_ variable: String) {
        snippetBody += variable
    }

    private func saveSnippet() {
        guard var updated = snippet else { return }
        updated.title = title.trimmingCharacters(in: .whitespaces)
        updated.body = snippetBody.trimmingCharacters(in: .whitespaces)
        updated.folder = folder.trimmingCharacters(in: .whitespaces).isEmpty ? nil : folder.trimmingCharacters(in: .whitespaces)
        updated.tags = parsedTags
        updated.updatedAt = Date()

        do {
            try SnippetRepository.shared.save(updated)
            snippet = updated
            hasChanges = false
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            onSaved?()

            withAnimation(.easeOut(duration: 0.2)) { showSavedToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.easeOut(duration: 0.3)) { showSavedToast = false }
            }
        } catch {
            errorMessage = String(localized: "Failed to save: \(error.localizedDescription)")
        }
    }

    private func performDelete() {
        guard let snippet = snippet else { return }
        do {
            try SnippetRepository.shared.delete(snippet)
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
        }
    }

    private func duplicateSnippet() {
        guard let snippet = snippet else { return }
        var copy = snippet
        copy.id = UUID()
        copy.title = "\(snippet.title) (Copy)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.lastUsedAt = nil

        do {
            try SnippetRepository.shared.save(copy)
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            AppState.shared.selectedSnippetId = copy.id
        } catch {
            errorMessage = String(localized: "Failed to duplicate: \(error.localizedDescription)")
        }
    }

    private func sendToTerminal() {
        guard let snippet = snippet else { return }
        let appState = AppState.shared
        guard let session = appState.currentSession else {
            errorMessage = String(localized: "No active terminal session")
            return
        }
        if hasChanges && canSave {
            saveSnippet()
        }
        try? SnippetRepository.shared.updateLastUsed(snippet)
        let rendered = snippet.render(with: session.host)
        session.write(rendered)
    }
}

// MARK: - Empty Selection Placeholder

struct SnippetEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.1), Color.purple.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                Circle()
                    .stroke(Color.purple.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                Image(systemName: "apple.terminal")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.5), Color.purple.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("Select a snippet to edit")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Choose a snippet from the list or create a new one")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
