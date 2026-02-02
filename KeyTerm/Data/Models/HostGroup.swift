//
//  HostGroup.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 主机分组模型 (HostGroup Model)
// 用于将多个 Host 归类到同一逻辑分组中，支持自定义图标和排序。
// 在侧边栏中以分组形式展示，方便用户按项目、环境等维度管理主机。
// 对应数据库表: hostGroup（通过 HostGroupRecord 进行 ORM 映射）
// ============================================================================

import Foundation

/// 主机分组模型
///
/// 将多个 SSH 主机归类到一个逻辑分组中。支持自定义名称、图标和排序顺序。
/// 在侧边栏中以树形结构展示，方便管理大量主机。
///
/// - SeeAlso: `Host.groupId`（通过 UUID 关联）、`HostGroupRecord`、`HostGroupRepository`
struct HostGroup: Codable, Identifiable, Hashable, Sendable {
    /// 分组唯一标识符
    var id: UUID
    /// 分组名称，显示在侧边栏中
    var name: String
    /// 分组图标名称（SF Symbols），nil 时使用默认图标
    var icon: String?
    /// 排序序号，数值越小越靠前
    var order: Int
    /// 记录创建时间
    var createdAt: Date

    /// 初始化主机分组实例
    ///
    /// - Parameter id: 唯一标识符，默认自动生成
    /// - Parameter name: 分组名称
    /// - Parameter icon: SF Symbols 图标名称，默认 nil
    /// - Parameter order: 排序序号，默认 0
    /// - Parameter createdAt: 创建时间，默认当前时间
    init(
        id: UUID = UUID(),
        name: String,
        icon: String? = nil,
        order: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.order = order
        self.createdAt = createdAt
    }
}
