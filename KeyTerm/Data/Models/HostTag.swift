//
//  HostTag.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// ============================================================================
// 主机标签模型 (HostTag Model)
// 预定义的标签目录，可分配给多个主机用于多维度筛选。
// 支持自定义颜色和排序，应用首次启动时会初始化默认标签。
// 对应数据库表: hostTag（通过 HostTagRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// 主机标签模型
///
/// 表示一个预定义的标签条目，可以被分配给多个主机（`Host.tags`）。
/// 支持自定义颜色（十六进制）和排序顺序，用于侧边栏的标签筛选功能。
///
/// - Note: 标签与主机的关系通过 `Host.tags` 字符串数组维护，而非外键关联。
/// - SeeAlso: `HostTagRecord`、`HostTagRepository`
struct HostTag: Codable, Identifiable, Hashable, Sendable {
    /// 标签唯一标识符
    var id: UUID
    /// 标签名称，数据库中有唯一约束
    var name: String
    /// 标签颜色的十六进制表示（如 "#EF4444"），nil 时使用默认颜色
    var colorHex: String?
    /// 排序序号，数值越小越靠前
    var order: Int
    /// 记录创建时间
    var createdAt: Date

    /// 初始化主机标签实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter name: 标签名称
    /// - Parameter colorHex: 十六进制颜色值，默认 nil
    /// - Parameter order: 排序序号，默认 0
    /// - Parameter createdAt: 创建时间，默认当前时间
    init(
        id: UUID = UUID(),
        name: String,
        colorHex: String? = nil,
        order: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.order = order
        self.createdAt = createdAt
    }

    /// 应用初始化时使用的默认标签集合
    ///
    /// 包含三个常用环境标签：生产环境（红色）、开发环境（绿色）、测试环境（黄色）。
    /// 仅在数据库中标签表为空时自动插入。
    static let defaults: [HostTag] = [
        HostTag(name: "Production", colorHex: "#EF4444", order: 0),
        HostTag(name: "Development", colorHex: "#22C55E", order: 1),
        HostTag(name: "Testing", colorHex: "#F59E0B", order: 2)
    ]
}
