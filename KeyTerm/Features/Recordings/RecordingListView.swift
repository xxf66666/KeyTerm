//
//  RecordingListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI
import UniformTypeIdentifiers

struct RecordingListView: View {
    @State private var appState = AppState.shared
    @State private var recordings: [SessionRecording] = []
    @State private var searchText = ""
    @State private var selectedHostFilter: String? = nil
    @State private var showingDeleteAlert = false
    @State private var recordingToDelete: SessionRecording?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            filterBar

            Divider()

            if recordings.isEmpty && searchText.isEmpty {
                emptyState
            } else if filteredRecordings.isEmpty {
                noResultsState
            } else {
                List(selection: Binding(
                    get: {
                        recordings.first { $0.id == appState.selectedRecordingId }
                    },
                    set: { recording in
                        appState.selectedRecordingId = recording?.id
                    }
                )) {
                    ForEach(filteredRecordings) { recording in
                        RecordingRowView(
                            recording: recording,
                            isSelected: recording.id == appState.selectedRecordingId
                        )
                        .tag(recording)
                        .contextMenu {
                            recordingContextMenu(for: recording)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .alert("Delete Recording", isPresented: $showingDeleteAlert, presenting: recordingToDelete) { recording in
            Button("Delete", role: .destructive) {
                deleteRecording(recording)
            }
            Button("Cancel", role: .cancel) {}
        } message: { recording in
            Text("Are you sure you want to delete \"\(recording.displayTitle)\"? The recording file will also be removed.")
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let error = errorMessage { Text(error) }
        }
        .onAppear { loadRecordings() }
        .onReceive(NotificationCenter.default.publisher(for: .recordingsDidChange)) { _ in
            loadRecordings()
        }
    }

    // MARK: - Views

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange, Color.orange.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("Recordings")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()

                if !recordings.isEmpty {
                    Text("\(filteredRecordings.count)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(Color.orange.opacity(0.8))
                        )
                }
            }

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search recordings...", text: $searchText)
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

    private var filterBar: some View {
        HStack(spacing: 8) {
            // Server dropdown
            Menu {
                Button {
                    selectedHostFilter = nil
                } label: {
                    HStack {
                        Text(String(localized: "All Servers"))
                        if selectedHostFilter == nil {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !uniqueHosts.isEmpty {
                    Divider()

                    ForEach(uniqueHosts, id: \.self) { host in
                        Button {
                            selectedHostFilter = host
                        } label: {
                            HStack {
                                Text(host)
                                if selectedHostFilter == host {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 10))
                    Text(selectedHostFilter ?? String(localized: "Server"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(selectedHostFilter != nil ? Color.orange.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(selectedHostFilter != nil ? Color.orange.opacity(0.5) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(selectedHostFilter != nil ? .orange : .secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // Clear filters button
            if hasActiveFilters {
                Button {
                    selectedHostFilter = nil
                    searchText = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                        Text(String(localized: "Clear"))
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
    }

    private var noResultsState: some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)

            VStack(spacing: 6) {
                Text("No Results")
                    .font(.system(size: 16, weight: .semibold))

                Text("Try adjusting your filters")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button {
                selectedHostFilter = nil
                searchText = ""
            } label: {
                Text("Clear Filters")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.orange.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.6), Color.orange.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No Recordings")
                    .font(.system(size: 16, weight: .semibold))

                Text("Record terminal sessions using the REC button in the status bar")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func recordingContextMenu(for recording: SessionRecording) -> some View {
        Button {
            appState.selectedRecordingId = recording.id
        } label: {
            Label("Play", systemImage: "play.fill")
        }

        Button {
            exportRecording(recording)
        } label: {
            Label("Export .cast File", systemImage: "square.and.arrow.up")
        }

        Divider()

        Button(role: .destructive) {
            recordingToDelete = recording
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - Computed

    private var uniqueHosts: [String] {
        let hosts = Set(recordings.map { $0.hostname })
        return hosts.sorted()
    }

    private var hasActiveFilters: Bool {
        selectedHostFilter != nil || !searchText.isEmpty
    }

    private var filteredRecordings: [SessionRecording] {
        var result = recordings

        // Host filter
        if let host = selectedHostFilter {
            result = result.filter { $0.hostname == host }
        }

        // Search text filter
        if !searchText.isEmpty {
            let keyword = searchText.lowercased()
            result = result.filter {
                $0.title.lowercased().contains(keyword) ||
                $0.hostAlias.lowercased().contains(keyword) ||
                $0.hostname.lowercased().contains(keyword)
            }
        }

        return result
    }

    // MARK: - Actions

    private func loadRecordings() {
        do {
            recordings = try SessionRecordingRepository.shared.getAll()
            if let selectedId = appState.selectedRecordingId,
               !recordings.contains(where: { $0.id == selectedId }) {
                appState.selectedRecordingId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load recordings: \(error.localizedDescription)")
        }
    }

    private func deleteRecording(_ recording: SessionRecording) {
        do {
            if appState.selectedRecordingId == recording.id {
                appState.selectedRecordingId = nil
            }
            try SessionRecordingRepository.shared.delete(recording)
            loadRecordings()
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to delete recording: \(error.localizedDescription)")
        }
    }

    private func exportRecording(_ recording: SessionRecording) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(recording.hostAlias)_\(recording.createdAt.formatted(.dateTime.year().month().day())).cast"
        panel.allowedContentTypes = [.data]

        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? FileManager.default.copyItem(
                    atPath: recording.filePath,
                    toPath: url.path
                )
            }
        }
    }
}

// MARK: - Notification Names
extension Notification.Name {
    static let recordingsDidChange = Notification.Name("recordingsDidChange")
}
