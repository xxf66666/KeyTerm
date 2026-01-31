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
    }

    // MARK: - Local Panel

    private var localPanel: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 12))
                    .foregroundStyle(.blue)
                Text("Local")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Button {
                    if let url = LocalFileBrowserHelper.selectFileForUpload() {
                        let remoteDest = controller.joinPath(controller.currentPath, url.lastPathComponent)
                        controller.upload(localPath: url.path, remotePath: remoteDest)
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
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // Path bar
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Text(localPath.path)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))

            Divider()

            // Local file list
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Parent directory
                    localFileRow(name: "..", icon: "folder.fill", iconColor: .blue, size: "--", date: "") {
                        localPath = localPath.deletingLastPathComponent()
                        refreshLocal()
                    }
                    Divider().padding(.leading, 40)

                    ForEach(localEntries) { entry in
                        localFileRow(
                            name: entry.name,
                            icon: entry.icon,
                            iconColor: entry.isDirectory ? .blue : .secondary,
                            size: entry.formattedSize,
                            date: entry.formattedDate
                        ) {
                            if entry.isDirectory {
                                localPath = entry.url
                                refreshLocal()
                            }
                        }
                        .contextMenu {
                            if !entry.isDirectory {
                                Button {
                                    let remoteDest = controller.joinPath(controller.currentPath, entry.name)
                                    controller.upload(localPath: entry.url.path, remotePath: remoteDest)
                                } label: {
                                    Label("Upload to Remote", systemImage: "arrow.up.circle")
                                }
                            }
                        }

                        if entry.id != localEntries.last?.id {
                            Divider().padding(.leading, 40)
                        }
                    }
                }
            }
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
                    // Go up one directory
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
                        controller.download(remotePath: remoteSrc, localPath: localDest)
                    }
                },
                onDelete: { entry in
                    let path = controller.joinPath(controller.currentPath, entry.name)
                    controller.remove(path, isDirectory: entry.isDirectory)
                }
            )
        }
    }

    // MARK: - Helpers

    private func refreshLocal() {
        localEntries = LocalFileBrowserHelper.listDirectory(localPath)
    }

    private func localFileRow(
        name: String,
        icon: String,
        iconColor: Color,
        size: String,
        date: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(iconColor)
                .frame(width: 20)

            Text(name)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)

            Spacer()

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
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: action)
    }
}
