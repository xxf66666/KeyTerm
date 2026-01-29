//
//  SnippetEditorView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI

struct SnippetEditorView: View {
    let snippet: Snippet?
    let onSave: (Snippet?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var snippetBody: String = ""
    @State private var folder: String = ""
    @State private var tagsInput: String = ""

    private var isEditing: Bool { snippet != nil }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            header

            Divider()

            // Form
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Title
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Title")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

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
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Command")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Menu {
                                Section("Variables") {
                                    Button("{{host}} - Host alias") {
                                        insertVariable("{{host}}")
                                    }
                                    Button("{{hostname}} - Hostname") {
                                        insertVariable("{{hostname}}")
                                    }
                                    Button("{{user}} - Username") {
                                        insertVariable("{{user}}")
                                    }
                                    Button("{{port}} - Port") {
                                        insertVariable("{{port}}")
                                    }
                                    Button("{{date}} - Current date") {
                                        insertVariable("{{date}}")
                                    }
                                    Button("{{time}} - Current time") {
                                        insertVariable("{{time}}")
                                    }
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

                        TextEditor(text: $snippetBody)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .frame(minHeight: 120)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )

                        Text("Enter the command to execute. Supports variables like {{hostname}}, {{user}}, etc.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }

                    // Folder
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Folder (Optional)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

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
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tags (Optional)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        TextField("Comma separated: nginx, restart, server", text: $tagsInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // Preview
                    if !snippetBody.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Preview")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            Text(snippetBody)
                                .font(.system(size: 12, design: .monospaced))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(red: 0.1, green: 0.1, blue: 0.12))
                                )
                                .foregroundStyle(.green)
                        }
                    }
                }
                .padding(24)
            }

            Divider()

            // Actions
            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 13, weight: .medium))
                        .frame(minWidth: 80)
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                Spacer()

                Button {
                    save()
                } label: {
                    Text(isEditing ? "Save Changes" : "Create Snippet")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(minWidth: 100)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(canSave ? Color.purple : Color.gray.opacity(0.3))
                )
                .foregroundStyle(canSave ? Color.white : Color.secondary)
            }
            .padding(16)
        }
        .frame(width: 500, height: 580)
        .onAppear {
            if let snippet = snippet {
                title = snippet.title
                snippetBody = snippet.body
                folder = snippet.folder ?? ""
                tagsInput = snippet.tags.joined(separator: ", ")
            }
        }
    }

    // MARK: - Views

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: isEditing ? "pencil" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(isEditing ? "Edit Snippet" : "New Snippet")
                    .font(.system(size: 16, weight: .semibold))

                Text(isEditing ? "Modify command snippet" : "Create a reusable command")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    // MARK: - Computed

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

    private func insertVariable(_ variable: String) {
        snippetBody += variable
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedBody = snippetBody.trimmingCharacters(in: .whitespaces)
        let trimmedFolder = folder.trimmingCharacters(in: .whitespaces)

        var newSnippet: Snippet
        if let existing = snippet {
            newSnippet = existing
            newSnippet.title = trimmedTitle
            newSnippet.body = trimmedBody
            newSnippet.folder = trimmedFolder.isEmpty ? nil : trimmedFolder
            newSnippet.tags = parsedTags
            newSnippet.updatedAt = Date()
        } else {
            newSnippet = Snippet(
                title: trimmedTitle,
                body: trimmedBody,
                tags: parsedTags,
                folder: trimmedFolder.isEmpty ? nil : trimmedFolder
            )
        }

        onSave(newSnippet)
        dismiss()
    }
}

#Preview {
    SnippetEditorView(snippet: nil) { _ in }
}
