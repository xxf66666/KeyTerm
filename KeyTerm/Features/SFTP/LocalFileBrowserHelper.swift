//
//  LocalFileBrowserHelper.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// 本地文件浏览辅助工具
//
// 本文件提供沙箱环境下的本地文件系统操作辅助方法，主要包括：
// - 通过 NSOpenPanel 选择本地文件/文件夹（用于上传或下载目的地）
// - 列出目录内容并转换为 LocalFileEntry 数据模型
// - 判断路径是否为目录
//
// 同时定义了 LocalFileEntry 模型，用于本地文件浏览器的数据展示。
//
// 依赖关系：
// - Foundation / AppKit：文件系统操作和系统面板
// - 被 SFTPBrowserView 使用
//
// 线程说明：
// - NSOpenPanel 相关方法必须在主线程（@MainActor）调用
// - listDirectory 和 isDirectory 是线程安全的
// ============================================================

import Foundation
import AppKit

/// 本地文件浏览辅助工具
///
/// 提供沙箱环境下的本地文件系统操作，包括通过系统面板选择文件/目录、
/// 列出目录内容等功能。所有 NSOpenPanel 方法均标记为 @MainActor。
struct LocalFileBrowserHelper {

    /// 弹出文件选择面板，让用户选择要上传的单个文件
    ///
    /// 通过 NSOpenPanel 显示文件选择对话框，仅允许选择文件（不含目录）。
    /// 在沙箱环境中通过用户交互获取文件访问权限。
    ///
    /// - Returns: 用户选中的文件 URL；取消选择时返回 nil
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

    /// 弹出目录选择面板，让用户选择下载的保存位置
    ///
    /// 通过 NSOpenPanel 显示目录选择对话框，仅允许选择目录。
    /// 用于指定远程文件下载到本地的目标文件夹。
    ///
    /// - Returns: 用户选中的目录 URL；取消选择时返回 nil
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

    /// 弹出文件/目录选择面板，让用户选择要上传的文件或文件夹
    ///
    /// 通过 NSOpenPanel 显示选择对话框，允许选择文件或目录。
    /// 用于上传操作，支持上传单个文件或整个文件夹。
    ///
    /// - Returns: 用户选中的文件或目录 URL；取消选择时返回 nil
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

    /// 判断指定 URL 是否指向一个目录
    ///
    /// - Parameter url: 要检查的文件系统 URL
    /// - Returns: 如果路径是目录返回 true，否则返回 false
    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue
    }

    /// 列出指定本地目录的内容
    ///
    /// 读取目录中的所有非隐藏文件和子目录，获取每个条目的元数据
    /// （是否为目录、文件大小、修改日期），并按以下规则排序：
    /// 1. 目录排在文件前面
    /// 2. 同类型条目按名称字母序排列（不区分大小写）
    ///
    /// - Parameter url: 要列出内容的目录 URL
    /// - Returns: 排序后的本地文件条目数组；读取失败时返回空数组
    static func listDirectory(_ url: URL) -> [LocalFileEntry] {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return contents.compactMap { fileURL -> LocalFileEntry? in
            // 获取文件资源属性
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
            // 排序规则：目录优先，然后按名称字母序
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

/// 本地文件条目数据模型
///
/// 表示本地文件浏览器中的一个文件或目录条目，包含文件名、路径、
/// 大小、修改日期等元数据，以及格式化显示和图标选择逻辑。
///
/// 遵循 `Identifiable` 和 `Hashable` 协议，用于 SwiftUI 列表渲染和比较。
struct LocalFileEntry: Identifiable, Hashable {
    /// 唯一标识符（每次创建实例时自动生成）
    let id = UUID()

    /// 文件系统 URL（完整路径）
    let url: URL

    /// 文件/文件夹名称
    let name: String

    /// 是否为目录
    let isDirectory: Bool

    /// 文件大小（字节数），目录为 0
    let size: Int64

    /// 最后修改日期
    let modifiedDate: Date?

    /// 格式化后的文件大小字符串
    ///
    /// 目录显示 "--"，文件使用 ByteCountFormatter 格式化（如 "1.2 MB"）
    var formattedSize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    /// 格式化后的修改日期字符串
    ///
    /// 无日期时显示 "--"，有日期时以 "月 日 时:分" 格式显示
    var formattedDate: String {
        guard let date = modifiedDate else { return "--" }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    /// 根据文件类型返回对应的 SF Symbols 图标名称
    ///
    /// 根据文件扩展名匹配不同的图标：
    /// - 目录：folder.fill
    /// - 文本文件（txt/md/log）：doc.text.fill
    /// - 代码文件（sh/py/rb/js 等）：chevron.left.forwardslash.chevron.right
    /// - 压缩文件（tar/gz/zip 等）：archivebox.fill
    /// - 图片文件（jpg/png/gif 等）：photo.fill
    /// - 其他文件：doc.fill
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
