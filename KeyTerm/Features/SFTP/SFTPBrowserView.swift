//
//  SFTPBrowserView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Dual-panel file browser (local + remote)
struct SFTPBrowserView: View {
    let controller: SFTPController
    @State private var localPath: URL = FileManager.default.homeDirectoryForCurrentUser
    @State private var localEntries: [LocalFileEntry] = []
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var selectedLocalId: UUID?
    @State private var selectedRemoteId: UUID?
    @State private var entryToDelete: SFTPFileEntry?
    @State private var showDeleteConfirm = false

    var body: some View {
        HSplitView {
            // Local panel
            localPanel
                .frame(minWidth: 300)

            // Remote panel
            remotePanel
                .frame(minWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refreshLocal()
        }
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                guard !newFolderName.isEmpty else { return }
                let path = controller.joinPath(controller.currentPath, newFolderName)
                controller.mkdir(path)
                newFolderName = ""
            }
            Button("Cancel", role: .cancel) {
                newFolderName = ""
            }
        } message: {
            Text("Enter a name for the new folder")
        }
        .alert("Confirm Delete", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                if let entry = entryToDelete {
                    let path = controller.joinPath(controller.currentPath, entry.name)
                    controller.remove(path, isDirectory: entry.isDirectory)
                    selectedRemoteId = nil
                }
                entryToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                entryToDelete = nil
            }
        } message: {
            if let entry = entryToDelete {
                Text("Are you sure you want to delete \"\(entry.name)\"?")
            }
        }
    }

    // MARK: - Local Panel

    private var localPanel: some View {
        VStack(spacing: 0) {
            // Header with Up and Refresh buttons
            HStack(spacing: 8) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 12))
                    .foregroundStyle(.blue)
                Text("Local")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Button {
                    localPath = localPath.deletingLastPathComponent()
                    refreshLocal()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("Go to Parent Directory")

                Button {
                    refreshLocal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // Breadcrumb path bar
            localBreadcrumbBar

            Divider()

            // Local file list
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Parent directory - single click navigates immediately
                    LocalFileRowView(
                        name: "..",
                        icon: "folder.fill",
                        iconColor: .blue,
                        size: "--",
                        date: "",
                        isDirectory: true,
                        isSelected: false,
                        hasDoubleClick: false,
                        singleClickAction: {
                            localPath = localPath.deletingLastPathComponent()
                            refreshLocal()
                        }
                    )
                    Divider().padding(.leading, 40)

                    ForEach(localEntries) { entry in
                        LocalFileRowView(
                            name: entry.name,
                            icon: entry.icon,
                            iconColor: entry.isDirectory ? .blue : .secondary,
                            size: entry.formattedSize,
                            date: entry.formattedDate,
                            isDirectory: entry.isDirectory,
                            isSelected: selectedLocalId == entry.id,
                            hasDoubleClick: true,
                            singleClickAction: {
                                selectedLocalId = entry.id
                            },
                            doubleClickAction: {
                                if entry.isDirectory {
                                    localPath = entry.url
                                    refreshLocal()
                                }
                            },
                            onUpload: {
                                let remoteDest = controller.joinPath(controller.currentPath, entry.name)
                                controller.upload(localPath: entry.url.path, remotePath: remoteDest, isDirectory: entry.isDirectory)
                            }
                        )
                        .contextMenu {
                            Button {
                                let remoteDest = controller.joinPath(controller.currentPath, entry.name)
                                controller.upload(localPath: entry.url.path, remotePath: remoteDest, isDirectory: entry.isDirectory)
                            } label: {
                                Label(
                                    entry.isDirectory ? "Upload Folder to Remote" : "Upload to Remote",
                                    systemImage: "arrow.up.circle"
                                )
                            }
                        }

                        if entry.id != localEntries.last?.id {
                            Divider().padding(.leading, 40)
                        }
                    }
                }
            }
        }
        .onChange(of: localPath) {
            selectedLocalId = nil
        }
    }

    // MARK: - Remote Panel

    private var remotePanel: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                    .font(.system(size: 12))
                    .foregroundStyle(.teal)
                Text("Remote")
                    .font(.system(size: 13, weight: .semibold))

                Text(controller.host.hostname)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    if let url = LocalFileBrowserHelper.selectItemForUpload() {
                        let isDir = LocalFileBrowserHelper.isDirectory(url)
                        let remoteDest = controller.joinPath(controller.currentPath, url.lastPathComponent)
                        controller.upload(localPath: url.path, remotePath: remoteDest, isDirectory: isDir)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 10))
                        Text("Upload")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.blue.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
                .help("Upload file or folder to current remote directory")

                Button {
                    newFolderName = ""
                    showNewFolderAlert = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 10))
                        Text("New Folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.teal.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
                .help("Create new folder in current remote directory")

                Button {
                    if let entry = selectedRemoteEntry {
                        entryToDelete = entry
                        showDeleteConfirm = true
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                        Text("Delete")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(selectedRemoteId != nil ? .red : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selectedRemoteId != nil ? Color.red.opacity(0.1) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .help("Delete selected item")
                .disabled(selectedRemoteId == nil)

                Button {
                    let parent = (controller.currentPath as NSString).deletingLastPathComponent
                    controller.changeDirectory(parent)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11))
                        .foregroundStyle(.teal)
                }
                .buttonStyle(.plain)
                .help("Go to Parent Directory")
                .disabled(controller.currentPath == "/")

                Button {
                    controller.listDirectory()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(.teal)
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            SFTPFileListView(
                entries: controller.entries,
                currentPath: controller.currentPath,
                selectedEntryId: $selectedRemoteId,
                onNavigate: { entry in
                    if entry.name == ".." {
                        let parent = (controller.currentPath as NSString).deletingLastPathComponent
                        controller.changeDirectory(parent)
                    } else {
                        controller.changeDirectory(controller.joinPath(controller.currentPath, entry.name))
                    }
                },
                onDownload: { entry in
                    if let destDir = LocalFileBrowserHelper.selectDownloadDirectory() {
                        let remoteSrc = controller.joinPath(controller.currentPath, entry.name)
                        let localDest = destDir.appendingPathComponent(entry.name).path
                        controller.download(remotePath: remoteSrc, localPath: localDest, isDirectory: entry.isDirectory)
                    }
                },
                onDelete: { entry in
                    entryToDelete = entry
                    showDeleteConfirm = true
                },
                onPathNavigate: { path in
                    controller.changeDirectory(path)
                }
            )
        }
    }

    // MARK: - Local Breadcrumb Path Bar

    private var localBreadcrumbBar: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let segments = localPathSegments
                    ForEach(segments.indices, id: \.self) { index in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8))
                                .foregroundStyle(.quaternary)
                        }

                        Button {
                            let targetPath = buildLocalPath(upTo: index, from: segments)
                            localPath = URL(fileURLWithPath: targetPath)
                            refreshLocal()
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
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
    }

    private var localPathSegments: [String] {
        let path = localPath.path
        if path == "/" { return ["/"] }
        var segments = ["/"]
        segments.append(contentsOf: path.split(separator: "/").map(String.init))
        return segments
    }

    private func buildLocalPath(upTo index: Int, from segments: [String]) -> String {
        if index == 0 { return "/" }
        return "/" + segments[1...index].joined(separator: "/")
    }

    // MARK: - Helpers

    private var selectedRemoteEntry: SFTPFileEntry? {
        guard let id = selectedRemoteId else { return nil }
        return controller.entries.first { $0.id == id }
    }

    private func refreshLocal() {
        localEntries = LocalFileBrowserHelper.listDirectory(localPath)
    }
}

/// Individual local file row with selection and hover upload button
private struct LocalFileRowView: View {
    let name: String
    let icon: String
    let iconColor: Color
    let size: String
    let date: String
    let isDirectory: Bool
    let isSelected: Bool
    let hasDoubleClick: Bool
    var singleClickAction: (() -> Void)?
    var doubleClickAction: (() -> Void)?
    var onUpload: (() -> Void)?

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
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(iconColor)
                .frame(width: 20)

            Text(name)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)

            Spacer()

            if isHovered && onUpload != nil {
                Button {
                    onUpload?()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help(isDirectory ? "Upload Folder to Remote" : "Upload to Remote")
                .transition(.opacity)
            }

            Text(size)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)

            Text(date)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 100, alignment: .trailing)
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
