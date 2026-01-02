//
//  ImportSSHConfigView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

import SwiftUI
import UniformTypeIdentifiers

struct ImportSSHConfigView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var result: ImportResult?
    @State private var errorMessage: String?
    @State private var showingFilePicker = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            header

            Divider()

            // Content
            if importing {
                importingView
            } else if let result {
                resultView(result)
            } else {
                optionsView
            }

            Divider()

            // Footer
            footer
        }
        .frame(width: 500, height: result != nil ? 450 : 350)
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { fileResult in
            handleFileSelection(fileResult)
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
    }

    // MARK: - Views

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Import SSH Config")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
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

    private var optionsView: some View {
        VStack(spacing: 24) {
            // Description
            VStack(spacing: 8) {
                Text("Import hosts from SSH config file")
                    .font(.system(size: 14))

                Text("Choose where to import from:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            // Options
            VStack(spacing: 12) {
                // Default location
                Button {
                    importDefault()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Default Location")
                                .font(.system(size: 14, weight: .medium))

                            Text("~/.ssh/config")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                // Custom file
                Button {
                    showingFilePicker = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Choose File...")
                                .font(.system(size: 14, weight: .medium))

                            Text("Select a custom SSH config file")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
        }
        .padding(24)
    }

    private var importingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)

            Text("Importing hosts...")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultView(_ result: ImportResult) -> some View {
        VStack(spacing: 20) {
            // Summary
            VStack(spacing: 12) {
                Image(systemName: result.hasErrors ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(result.hasErrors ? .orange : .green)

                Text("Import Complete")
                    .font(.system(size: 18, weight: .semibold))

                // Stats
                HStack(spacing: 24) {
                    StatView(label: "Imported", value: result.imported, color: .green)
                    StatView(label: "Skipped", value: result.skipped, color: .orange)
                    StatView(label: "Errors", value: result.errors.count, color: .red)
                }
            }

            // Errors list
            if result.hasErrors {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Errors")
                        .font(.system(size: 13, weight: .semibold))

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(result.errors, id: \.0) { host, error in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.red)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(host)
                                            .font(.system(size: 12, weight: .medium, design: .monospaced))

                                        Text(error)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .frame(maxHeight: 150)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                }
            }
        }
        .padding(24)
    }

    private var footer: some View {
        HStack {
            Spacer()

            if result != nil {
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(minWidth: 70)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan)
                )
                .foregroundStyle(.white)
            } else {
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
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    // MARK: - Actions

    private func importDefault() {
        Task {
            importing = true

            do {
                let importResult = try await SSHConfigImporter.importDefaultConfig(overwriteExisting: false)
                await MainActor.run {
                    result = importResult
                    importing = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    importing = false
                }
            }
        }
    }

    private func handleFileSelection(_ fileResult: Result<[URL], Error>) {
        switch fileResult {
        case .success(let urls):
            guard let url = urls.first else { return }

            Task {
                importing = true

                do {
                    let importResult = try await SSHConfigImporter.importConfig(from: url, overwriteExisting: false)
                    await MainActor.run {
                        result = importResult
                        importing = false
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        importing = false
                    }
                }
            }

        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Stat View

struct StatView: View {
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(color)

            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ImportSSHConfigView()
}
