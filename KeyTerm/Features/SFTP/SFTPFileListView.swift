//
//  SFTPFileListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Reusable file list view for both local and remote file browsers
struct SFTPFileListView: View {
    let entries: [SFTPFileEntry]
    let currentPath: String
    var onNavigate: ((SFTPFileEntry) -> Void)?
    var onDownload: ((SFTPFileEntry) -> Void)?
    var onDelete: ((SFTPFileEntry) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // Path bar
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Text(currentPath)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Text("\(entries.count) items")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))

            Divider()

            // Column headers
            HStack(spacing: 0) {
                Text("Name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Size")
                    .frame(width: 80, alignment: .trailing)
                Text("Permissions")
                    .frame(width: 100, alignment: .trailing)
                Text("Modified")
                    .frame(width: 120, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))

            Divider()

            // File list
            if entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text("Empty directory")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // Parent directory entry
                        if currentPath != "/" {
                            fileRow(
                                name: "..",
                                icon: "folder.fill",
                                iconColor: .blue,
                                size: "--",
                                permissions: "",
                                modified: ""
                            ) {
                                let parent = (currentPath as NSString).deletingLastPathComponent
                                onNavigate?(SFTPFileEntry(name: "..", isDirectory: true))
                            }
                            Divider().padding(.leading, 40)
                        }

                        ForEach(entries) { entry in
                            fileRow(
                                name: entry.name,
                                icon: entry.icon,
                                iconColor: colorForEntry(entry),
                                size: entry.formattedSize,
                                permissions: entry.permissions,
                                modified: entry.modifiedDate
                            ) {
                                if entry.isDirectory {
                                    onNavigate?(entry)
                                } else {
                                    // Double-click file triggers download
                                    onDownload?(entry)
                                }
                            }
                            .contextMenu {
                                if entry.isDirectory {
                                    Button {
                                        onNavigate?(entry)
                                    } label: {
                                        Label("Open", systemImage: "folder")
                                    }
                                }

                                if !entry.isDirectory {
                                    Button {
                                        onDownload?(entry)
                                    } label: {
                                        Label("Download", systemImage: "arrow.down.circle")
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    onDelete?(entry)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }

                            if entry.id != entries.last?.id {
                                Divider().padding(.leading, 40)
                            }
                        }
                    }
                }
            }
        }
    }

    private func fileRow(
        name: String,
        icon: String,
        iconColor: Color,
        size: String,
        permissions: String,
        modified: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(iconColor)
                    .frame(width: 20)

                Text(name)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(size)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)

            Text(permissions)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 100, alignment: .trailing)

            Text(modified)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: action)
    }

    private func colorForEntry(_ entry: SFTPFileEntry) -> Color {
        switch entry.iconColor {
        case "blue": return .blue
        case "green": return .green
        case "orange": return .orange
        case "purple": return .purple
        case "cyan": return .cyan
        default: return .secondary
        }
    }
}
