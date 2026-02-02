//
//  SFTPFileEntry.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// SFTP 文件条目模型
// ============================================================================
// 本文件定义了 SFTP 远程文件/目录条目的数据模型。
// 该模型仅存在于内存中，不持久化到数据库，每次目录列表刷新时重新创建。
//
// 职责：
//   1. 存储从 `ls -la` 输出解析的文件元数据
//   2. 提供 UI 展示所需的计算属性（图标、颜色、格式化大小）
//
// 关联组件：
//   - SFTPOutputParser: 负责创建本模型的实例（从文本解析）
//   - SFTPController: 持有 entries 数组，驱动文件浏览器 UI
// ============================================================================

import Foundation

// MARK: - SFTP 文件条目数据模型

/// 远程文件或目录条目
///
/// 表示通过 SFTP 浏览远程文件系统时获取的单个文件/目录信息。
/// 仅存在于内存中，不进行持久化存储。每次执行 `ls -la` 命令后，
/// 由 `SFTPOutputParser.parseDirectoryListing` 重新解析生成。
///
/// 遵循 `Identifiable` 协议以支持 SwiftUI 列表渲染，
/// 遵循 `Hashable` 协议以支持集合操作和差异比较。
struct SFTPFileEntry: Identifiable, Hashable {
    /// 唯一标识符，每次创建时自动生成
    let id = UUID()
    /// 文件或目录名称
    var name: String
    /// 是否为目录（由权限字符串首字符 'd' 决定）
    var isDirectory: Bool
    /// 文件大小（字节），目录通常为 4096
    var size: Int64
    /// Unix 权限字符串（如 "-rw-r--r--" 或 "drwxr-xr-x"）
    var permissions: String
    /// 最后修改日期字符串（如 "Jan 30 12:00"）
    var modifiedDate: String
    /// 文件所有者用户名
    var owner: String
    /// 文件所属组名
    var group: String

    /// 初始化文件条目
    /// - Parameters:
    ///   - name: 文件或目录名称
    ///   - isDirectory: 是否为目录，默认 false
    ///   - size: 文件大小（字节），默认 0
    ///   - permissions: Unix 权限字符串，默认空字符串
    ///   - modifiedDate: 最后修改日期字符串，默认空字符串
    ///   - owner: 所有者用户名，默认空字符串
    ///   - group: 所属组名，默认空字符串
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

// MARK: - 显示相关的计算属性
extension SFTPFileEntry {

    /// SF Symbols 图标名称，根据文件类型返回对应图标
    ///
    /// 判断策略（按优先级）：
    /// 1. 目录 -> folder.fill
    /// 2. 根据文件扩展名匹配具体类型：
    ///    - 文本文件（txt/md/log）-> doc.text.fill
    ///    - 代码文件（sh/py/js/swift 等）-> chevron.left.forwardslash.chevron.right
    ///    - 压缩文件（tar/gz/zip 等）-> archivebox.fill
    ///    - 图片文件（jpg/png/gif 等）-> photo.fill
    ///    - 配置文件（conf/yml/json 等）-> gearshape.fill
    /// 3. 其他文件 -> doc.fill（通用文档图标）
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

    /// 图标颜色名称，根据文件类型返回对应颜色标识
    ///
    /// 颜色映射：
    /// - 目录: blue（蓝色）
    /// - 代码文件: green（绿色）
    /// - 压缩文件: orange（橙色）
    /// - 图片文件: purple（紫色）
    /// - 配置文件: cyan（青色）
    /// - 其他文件: secondary（次要色，跟随系统主题）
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

    /// 格式化后的文件大小字符串
    ///
    /// 目录显示 "--"，文件使用 `ByteCountFormatter` 格式化为人类可读格式
    /// （如 "1.2 MB"、"4 KB"）。
    var formattedSize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
