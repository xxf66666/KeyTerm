//
//  SFTPFileEntry.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Represents a remote file or directory entry (memory-only, not persisted)
struct SFTPFileEntry: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var isDirectory: Bool
    var size: Int64
    var permissions: String
    var modifiedDate: String
    var owner: String
    var group: String

    init(
        name: String,
        isDirectory: Bool = false,
        size: Int64 = 0,
        permissions: String = "",
        modifiedDate: String = "",
        owner: String = "",
        group: String = ""
    ) {
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.permissions = permissions
        self.modifiedDate = modifiedDate
        self.owner = owner
        self.group = group
    }
}

// MARK: - Display
extension SFTPFileEntry {
    var icon: String {
        if isDirectory { return "folder.fill" }
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "txt", "md", "log": return "doc.text.fill"
        case "sh", "bash", "zsh", "py", "rb", "js", "ts", "swift", "go", "rs":
            return "chevron.left.forwardslash.chevron.right"
        case "tar", "gz", "zip", "bz2", "xz", "7z": return "archivebox.fill"
        case "jpg", "jpeg", "png", "gif", "svg", "webp": return "photo.fill"
        case "conf", "cfg", "ini", "yml", "yaml", "json", "xml", "toml":
            return "gearshape.fill"
        default: return "doc.fill"
        }
    }

    var iconColor: String {
        if isDirectory { return "blue" }
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "sh", "bash", "zsh", "py", "rb", "js", "ts", "swift", "go", "rs":
            return "green"
        case "tar", "gz", "zip", "bz2", "xz", "7z": return "orange"
        case "jpg", "jpeg", "png", "gif", "svg", "webp": return "purple"
        case "conf", "cfg", "ini", "yml", "yaml", "json", "xml", "toml":
            return "cyan"
        default: return "secondary"
        }
    }

    var formattedSize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
