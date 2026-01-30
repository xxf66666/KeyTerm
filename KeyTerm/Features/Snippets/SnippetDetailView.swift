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
            // Header
            editorHeader

            Divider()

            // Form
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Title
                    fieldSection(label: "Title") {
                        TextField("e.g., Restart Nginx", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // Command
                    fieldSection(label: "Command") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Spacer()
                                variableMenu
                            }

                            TextEditor(text: $snippetBody)
                                .font(.system(size: 13, design: .monospaced))
                                .scrollContentBackground(.hidden)
                                .padding(10)
                                .frame(minHeight: 140)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                )

                            Text("Supports variables: {{hostname}}, {{user}}, {{port}}, {{host}}, {{date}}, {{time}}")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    // Preview
                    if !snippetBody.trimmingCharacters(in: .whitespaces).isEmpty {
                        fieldSection(label: "Preview") {
                            Text(snippetBody)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.green)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(red: 0.08, green: 0.08, blue: 0.1))
                                )
                        }
                    }

                    // Folder
                    fieldSection(label: "Folder (Optional)") {
                        TextField("e.g., Docker, System, Deploy", text: $folder)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // Tags
                    fieldSection(label: "Tags (Optional)") {
                        TextField("Comma separated: nginx, restart, server", text: $tagsInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // Meta info
                    if let snippet = snippet {
                        metaInfoSection(snippet)
                    }
                }
                .padding(24)
            }

            Divider()

            // Bottom actions bar
            bottomBar
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
        .onChange(of: title) { _, _ in hasChanges = true }
        .onChange(of: snippetBody) { _, _ in hasChanges = true }
        .onChange(of: folder) { _, _ in hasChanges = true }
        .onChange(of: tagsInput) { _, _ in hasChanges = true }
    }

    // MARK: - Header

    private var editorHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: "pencil")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Edit Snippet")
                    .font(.system(size: 16, weight: .semibold))

                if let snippet = snippet {
                    Text("Created \(snippet.createdAt.formatted(.dateTime.year().month().day()))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Saved toast
            if showSavedToast {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                    Text("Saved")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.green)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Variable Menu

    private var variableMenu: some View {
        Menu {
            Section("Variables") {
                Button("{{host}} - Host alias") { insertVariable("{{host}}") }
                Button("{{hostname}} - Hostname") { insertVariable("{{hostname}}") }
                Button("{{user}} - Username") { insertVariable("{{user}}") }
                Button("{{port}} - Port") { insertVariable("{{port}}") }
                Button("{{date}} - Current date") { insertVariable("{{date}}") }
                Button("{{time}} - Current time") { insertVariable("{{time}}") }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces")
                Text("Insert Variable")
            }
            .font(.system(size: 11))
            .foregroundStyle(.purple)
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: - Meta Info

    private func metaInfoSection(_ snippet: Snippet) -> some View {
        VStack(spacing: 0) {
            Divider().padding(.bottom, 12)

            HStack(spacing: 24) {
                metaItem(label: "Created", value: snippet.createdAt.formatted(.dateTime.year().month().day()))
                metaItem(label: "Updated", value: snippet.updatedAt.formatted(.dateTime.year().month().day()))
                if let lastUsed = snippet.lastUsedAt {
                    metaItem(label: "Last Used", value: lastUsed.formatted(.dateTime.year().month().day()))
                }
                Spacer()
            }
        }
    }

    private func metaItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            // Send to Terminal
            Button {
                sendToTerminal()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane.fill")
                    Text("Send")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.purple)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.purple.opacity(0.1))
            )

            // Duplicate
            Button {
                duplicateSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.square.on.square")
                    Text("Duplicate")
                }
                .font(.system(size: 12, weight: .medium))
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
                HStack(spacing: 5) {
                    Image(systemName: "trash")
                    Text("Delete")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.red.opacity(0.1))
            )

            // Save
            Button {
                saveSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                    Text("Save")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(canSave ? Color.purple : Color.gray.opacity(0.3))
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Helpers

    @ViewBuilder
    private func fieldSection<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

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

            withAnimation { showSavedToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation { showSavedToast = false }
            }
        } catch {
            errorMessage = "Failed to save: \(error.localizedDescription)"
        }
    }

    private func performDelete() {
        guard let snippet = snippet else { return }
        do {
            try SnippetRepository.shared.delete(snippet)
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            onDelete?()
        } catch {
            errorMessage = "Failed to delete: \(error.localizedDescription)"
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
            // Select the new copy
            AppState.shared.selectedSnippetId = copy.id
        } catch {
            errorMessage = "Failed to duplicate: \(error.localizedDescription)"
        }
    }

    private func sendToTerminal() {
        guard let snippet = snippet else { return }
        let appState = AppState.shared
        guard let session = appState.currentSession else {
            errorMessage = "No active terminal session"
            return
        }
        // Save first if there are changes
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
        VStack(spacing: 16) {
            Image(systemName: "apple.terminal")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.purple.opacity(0.4), Color.purple.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Select a snippet to edit")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
