//
//  LocalFileBrowserHelper.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation
import AppKit

/// Helpers for sandboxed local file browsing via NSOpenPanel and BookmarkManager
struct LocalFileBrowserHelper {

    /// Show open panel to select a file for upload
    @MainActor
    static func selectFileForUpload() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Select a file to upload"

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Show open panel to select a directory for download destination
    @MainActor
    static func selectDownloadDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select download destination"

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Show open panel to select a file or directory for upload
    @MainActor
    static func selectItemForUpload() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select a file or folder to upload"

        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Check if a URL points to a directory
    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue
    }

    /// List contents of a local directory
    static func listDirectory(_ url: URL) -> [LocalFileEntry] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return contents.compactMap { fileURL -> LocalFileEntry? in
            guard let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            return LocalFileEntry(
                url: fileURL,
                name: fileURL.lastPathComponent,
                isDirectory: values.isDirectory ?? false,
                size: Int64(values.fileSize ?? 0),
                modifiedDate: values.contentModificationDate
            )
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

/// Local file entry for the browser
struct LocalFileEntry: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64
    let modifiedDate: Date?

    var formattedSize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String {
        guard let date = modifiedDate else { return "--" }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    var icon: String {
        if isDirectory { return "folder.fill" }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "txt", "md", "log": return "doc.text.fill"
        case "sh", "py", "rb", "js", "ts", "swift", "go", "rs":
            return "chevron.left.forwardslash.chevron.right"
        case "tar", "gz", "zip", "bz2", "xz": return "archivebox.fill"
        case "jpg", "jpeg", "png", "gif", "svg": return "photo.fill"
        default: return "doc.fill"
        }
    }
}
