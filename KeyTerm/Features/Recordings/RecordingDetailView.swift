//
//  RecordingDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI
import UniformTypeIdentifiers

struct RecordingDetailView: View {
    let recordingId: UUID
    var onDelete: (() -> Void)?

    @State private var recording: SessionRecording?
    @State private var showDeleteAlert = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let recording = recording {
                detailContent(recording)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadRecording() }
        .onChange(of: recordingId) { _, _ in
            loadRecording()
        }
        .alert("Delete Recording", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete this recording? The file will also be removed.")
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - Detail Content

    private func detailContent(_ recording: SessionRecording) -> some View {
        VStack(spacing: 0) {
            compactHeader(recording)
            Divider()

            RecordingLogView(filePath: recording.filePath)
                .id(recordingId)

            Divider()
            bottomBar(recording)
        }
    }

    // MARK: - Compact Header

    private func compactHeader(_ recording: SessionRecording) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(recording.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(recording.hostname)
                    Text("·")
                    Text(recording.formattedDuration)
                    Text("·")
                    Text(recording.createdAt.formatted(.dateTime.month().day().hour().minute()))
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Bottom Bar

    private func bottomBar(_ recording: SessionRecording) -> some View {
        HStack(spacing: 10) {
            // Export
            Button {
                exportRecording(recording)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11))
                    Text("Export")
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
            .help("Delete Recording")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - Actions

    private func loadRecording() {
        recording = try? SessionRecordingRepository.shared.get(id: recordingId)
    }

    private func performDelete() {
        guard let recording = recording else { return }
        do {
            try SessionRecordingRepository.shared.delete(recording)
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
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

// MARK: - Empty Detail View

struct RecordingEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.1), Color.orange.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                Circle()
                    .stroke(Color.orange.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.5), Color.orange.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("Select a recording to view")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Choose a recording from the list to view details or play")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
