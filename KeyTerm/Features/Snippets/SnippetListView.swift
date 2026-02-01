//
//  SnippetListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI

struct SnippetListView: View {
    @State private var appState = AppState.shared
    @State private var snippets: [Snippet] = []
    @State private var showingDeleteAlert = false
    @State private var snippetToDelete: Snippet?
    @State private var errorMessage: String?
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            // Header
            header

            Divider()

            // List
            if snippets.isEmpty && searchText.isEmpty {
                emptyState
            } else {
                List(selection: Binding(
                    get: {
                        snippets.first { $0.id == appState.selectedSnippetId }
                    },
                    set: { snippet in
                        appState.selectedSnippetId = snippet?.id
                    }
                )) {
                    ForEach(filteredSnippets) { snippet in
                        SnippetRowView(
                            snippet: snippet,
                            isSelected: snippet.id == appState.selectedSnippetId
                        )
                        .tag(snippet)
                        .contextMenu {
                            snippetContextMenu(for: snippet)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .alert("Delete Snippet", isPresented: $showingDeleteAlert, presenting: snippetToDelete) { snippet in
            Button("Delete", role: .destructive) {
                deleteSnippet(snippet)
            }
            Button("Cancel", role: .cancel) {}
        } message: { snippet in
            Text("Are you sure you want to delete \"\(snippet.title)\"?")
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
            loadSnippets()
        }
        .onReceive(NotificationCenter.default.publisher(for: .snippetsDidChange)) { _ in
            loadSnippets()
        }
    }

    // MARK: - Views

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "apple.terminal")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple, Color.purple.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("Command Snippets")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()

                Button {
                    createNewSnippet()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("New Snippet")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.purple)
                        .shadow(color: Color.purple.opacity(0.3), radius: 6, y: 2)
                )
            }

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search snippets...", text: $searchText)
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
                    .stroke(Color.purple.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "apple.terminal")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.6), Color.purple.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No Snippets")
                    .font(.system(size: 16, weight: .semibold))

                Text("Save frequently used commands for quick access")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button {
                createNewSnippet()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Create Snippet")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.purple)
                    .shadow(color: Color.purple.opacity(0.3), radius: 6, y: 2)
            )
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func snippetContextMenu(for snippet: Snippet) -> some View {
        Button {
            sendSnippetToTerminal(snippet)
        } label: {
            Label("Send to Terminal", systemImage: "paperplane")
        }

        Divider()

        Button {
            duplicateSnippet(snippet)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }

        Divider()

        Button(role: .destructive) {
            snippetToDelete = snippet
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Computed

    private var filteredSnippets: [Snippet] {
        if searchText.isEmpty {
            return snippets
        }
        let keyword = searchText.lowercased()
        return snippets.filter { snippet in
            snippet.title.lowercased().contains(keyword) ||
            snippet.body.lowercased().contains(keyword) ||
            snippet.tags.contains { $0.lowercased().contains(keyword) }
        }
    }

    // MARK: - Actions

    private func loadSnippets() {
        do {
            snippets = try SnippetRepository.shared.getAll()
            // Clear selection if snippet no longer exists
            if let selectedId = appState.selectedSnippetId,
               !snippets.contains(where: { $0.id == selectedId }) {
                appState.selectedSnippetId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load snippets: \(error.localizedDescription)")
        }
    }

    private func createNewSnippet() {
        let newSnippet = Snippet(
            title: "New Snippet",
            body: ""
        )
        do {
            try SnippetRepository.shared.save(newSnippet)
            loadSnippets()
            appState.selectedSnippetId = newSnippet.id
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to create snippet: \(error.localizedDescription)")
        }
    }

    private func deleteSnippet(_ snippet: Snippet) {
        do {
            if appState.selectedSnippetId == snippet.id {
                appState.selectedSnippetId = nil
            }
            try SnippetRepository.shared.delete(snippet)
            loadSnippets()
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to delete snippet: \(error.localizedDescription)")
        }
    }

    private func duplicateSnippet(_ snippet: Snippet) {
        var copy = snippet
        copy.id = UUID()
        copy.title = "\(snippet.title) (Copy)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.lastUsedAt = nil

        do {
            try SnippetRepository.shared.save(copy)
            loadSnippets()
            appState.selectedSnippetId = copy.id
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to duplicate snippet: \(error.localizedDescription)")
        }
    }

    private func sendSnippetToTerminal(_ snippet: Snippet) {
        guard let session = appState.currentSession else {
            errorMessage = String(localized: "No active terminal session")
            return
        }
        try? SnippetRepository.shared.updateLastUsed(snippet)
        let renderedCommand = snippet.render(with: session.host)
        session.write(renderedCommand)
    }
}

// MARK: - Snippet Row View

struct SnippetRowView: View {
    let snippet: Snippet
    var isSelected: Bool = false
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: "terminal")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: 4) {
                // Title
                Text(snippet.title)
                    .font(.system(size: 13, weight: .medium))

                // Command preview
                Text(snippet.body)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            // Tags
            if !snippet.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(snippet.tags.prefix(2), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.purple.opacity(0.1))
                            )
                            .foregroundStyle(.purple)
                    }
                    if snippet.tags.count > 2 {
                        Text("+\(snippet.tags.count - 2)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Chevron indicator
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.purple : Color.gray.opacity(0.4))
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
}

// MARK: - Notification Names

extension Notification.Name {
    static let snippetsDidChange = Notification.Name("snippetsDidChange")
}

#Preview {
    SnippetListView()
        .frame(width: 600, height: 400)
}
