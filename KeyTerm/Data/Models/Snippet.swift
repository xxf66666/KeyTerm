//
//  Snippet.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 命令片段模型 (Snippet Model)
// 存储用户常用的 SSH 命令片段，支持文件夹分组、标签分类和变量模板替换。
// 在 Command Palette (Cmd+K) 中快速搜索和插入。
// 对应数据库表: snippet（通过 SnippetRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// 命令片段模型
///
/// 存储可复用的 SSH 命令模板，支持变量占位符自动替换。用户可通过
/// Command Palette (Cmd+K) 快速搜索和插入片段到终端。
/// 支持文件夹和标签的双重分类体系。
///
/// - SeeAlso: `SnippetRecord`、`SnippetRepository`
struct Snippet: Codable, Identifiable, Hashable, Sendable {
    /// 片段唯一标识符
    var id: UUID
    /// 片段标题，用于列表展示和搜索
    var title: String
    /// 片段内容（命令文本），支持 `{{变量}}` 占位符
    var body: String
    /// 标签列表，用于分类筛选
    var tags: [String]
    /// 所属文件夹名称，nil 表示根目录
    var folder: String?
    /// 排序序号，数值越小越靠前
    var order: Int
    /// 记录创建时间
    var createdAt: Date
    /// 最后更新时间
    var updatedAt: Date
    /// 最后使用时间，用于"最近使用"排序
    var lastUsedAt: Date?

    /// 初始化命令片段实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter title: 片段标题
    /// - Parameter body: 命令内容
    /// - Parameter tags: 标签数组，默认空
    /// - Parameter folder: 文件夹名称，默认 nil（根目录）
    /// - Parameter order: 排序序号，默认 0
    /// - Parameter createdAt: 创建时间，默认当前时间
    /// - Parameter updatedAt: 更新时间，默认当前时间
    /// - Parameter lastUsedAt: 最后使用时间，默认 nil
    init(
        id: UUID = UUID(),
        title: String,
        body: String,
        tags: [String] = [],
        folder: String? = nil,
        order: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.tags = tags
        self.folder = folder
        self.order = order
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - 变量替换
extension Snippet {
    /// 将片段内容中的变量占位符替换为实际值
    ///
    /// 支持的占位符变量：
    /// - `{{date}}` → 当前日期（yyyy-MM-dd 格式）
    /// - `{{time}}` → 当前时间（HH:mm:ss 格式）
    /// - `{{host}}` → 主机别名
    /// - `{{hostname}}` → 主机地址
    /// - `{{user}}` → SSH 用户名
    /// - `{{port}}` → SSH 端口号
    ///
    /// - Parameter host: 当前连接的主机，nil 时变量替换为空字符串
    /// - Returns: 替换完成后的命令文本
    func render(with host: Host?) -> String {
        var result = body

        // 格式化当前日期和时间
        let now = Date()
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"

        // 定义占位符到实际值的映射表
        let replacements: [String: String] = [
            "{{date}}": dateFormatter.string(from: now),
            "{{time}}": timeFormatter.string(from: now),
            "{{host}}": host?.alias ?? "",
            "{{hostname}}": host?.hostname ?? "",
            "{{user}}": host?.user ?? "",
            "{{port}}": host.map { String($0.port) } ?? "22"
        ]

        // 逐一替换所有占位符
        for (placeholder, value) in replacements {
            result = result.replacingOccurrences(of: placeholder, with: value)
        }

        return result
    }
}
