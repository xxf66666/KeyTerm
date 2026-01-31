//
//  SFTPFileListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Reusable file list view for remote file browser
struct SFTPFileListView: View {
    let entries: [SFTPFileEntry]
    let currentPath: String
    var onNavigate: ((SFTPFileEntry) -> Void)?
    var onDownload: ((SFTPFileEntry) -> Void)?
    var onDelete: ((SFTPFileEntry) -> Void)?
    var onPathNavigate: ((String) -> Void)?

    @State private var selectedEntryId: UUID?

    var body: some View {
        VStack(spacing: 0) {
            // Breadcrumb path bar
            breadcrumbPathBar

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
                        // Parent directory entry - single click navigates immediately
                        if currentPath != "/" {
                            RemoteFileRowView(
                                name: "..",
                                icon: "folder.fill",
                                iconColor: .blue,
                                size: "--",
                                permissions: "",
                                modified: "",
                                isDirectory: true,
                                isSelected: false,
                                hasDoubleClick: false,
                                singleClickAction: {
                                    onNavigate?(SFTPFileEntry(name: "..", isDirectory: true))
                                }
                            )
                            Divider().padding(.leading, 40)
                        }

                        ForEach(entries) { entry in
                            RemoteFileRowView(
                                name: entry.name,
                                icon: entry.icon,
                                iconColor: colorForEntry(entry),
                                size: entry.formattedSize,
                                permissions: entry.permissions,
                                modified: entry.modifiedDate,
                                isDirectory: entry.isDirectory,
                                isSelected: selectedEntryId == entry.id,
                                hasDoubleClick: true,
                                singleClickAction: {
                                    selectedEntryId = entry.id
                                },
                                doubleClickAction: {
                                    if entry.isDirectory {
                                        onNavigate?(entry)
                                    } else {
                                        onDownload?(entry)
                                    }
                                },
                                onDownload: {
                                    onDownload?(entry)
                                },
                                onDelete: {
                                    onDelete?(entry)
                                }
                            )
                            .contextMenu {
                                if entry.isDirectory {
                                    Button {
                                        onNavigate?(entry)
                                    } label: {
                                        Label("Open", systemImage: "folder")
                                    }

                                    Button {
                                        onDownload?(entry)
                                    } label: {
                                        Label("Download Folder", systemImage: "arrow.down.circle")
                                    }
                                } else {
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
        .onChange(of: currentPath) {
            selectedEntryId = nil
        }
    }

    // MARK: - Breadcrumb Path Bar

    private var breadcrumbPathBar: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let segments = pathSegments
                    ForEach(segments.indices, id: \.self) { index in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8))
                                .foregroundStyle(.quaternary)
                        }

                        Button {
                            let targetPath = buildPath(upTo: index, from: segments)
                            onPathNavigate?(targetPath)
                        } label: {
                            Text(segments[index])
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(index == segments.count - 1 ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()

            Text("\(entries.count) items")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }

    private var pathSegments: [String] {
        if currentPath == "/" { return ["/"] }
        var segments = ["/"]
        segments.append(contentsOf: currentPath.split(separator: "/").map(String.init))
        return segments
    }

    private func buildPath(upTo index: Int, from segments: [String]) -> String {
        if index == 0 { return "/" }
        return "/" + segments[1...index].joined(separator: "/")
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

/// Individual remote file row with selection and hover download button
private struct RemoteFileRowView: View {
    let name: String
    let icon: String
    let iconColor: Color
    let size: String
    let permissions: String
    let modified: String
    let isDirectory: Bool
    let isSelected: Bool
    let hasDoubleClick: Bool
    var singleClickAction: (() -> Void)?
    var doubleClickAction: (() -> Void)?
    var onDownload: (() -> Void)?
    var onDelete: (() -> Void)?

    @State private var isHovered = false

    @ViewBuilder
    var body: some View {
        if hasDoubleClick {
            row
                .onTapGesture(count: 2) { doubleClickAction?() }
                .onTapGesture(count: 1) { singleClickAction?() }
        } else {
            row
                .onTapGesture { singleClickAction?() }
        }
    }

    private var row: some View {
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

            if isHovered {
                if onDownload != nil {
                    Button {
                        onDownload?()
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                    .help(isDirectory ? "Download Folder" : "Download")
                    .transition(.opacity)
                }

                if onDelete != nil {
                    Button {
                        onDelete?()
                    } label: {
                        Image(systemName: "trash.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("Delete")
                    .transition(.opacity)
                }

                Spacer().frame(width: 6)
            }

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
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : (isHovered ? Color(nsColor: .windowBackgroundColor).opacity(0.5) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}
