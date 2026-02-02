//
//  HostIconPicker.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// =============================================================================
// 主机图标选择器模块
//
// 本文件包含以下组件：
// 1. HostIconEntry   - 图标数据模型（支持 Asset 图片和 SF Symbol 两种类型）
// 2. HostIconView    - 图标渲染视图（根据 iconName 前缀自动选择渲染方式）
// 3. HostIconPicker  - 图标网格选择器（Linux 发行版 logo + 通用 SF Symbol）
//
// 图标标识格式：
//   - "asset:server-ubuntu"  → Asset Catalog 中的图片资源
//   - "sf:server.rack"       → SF Symbol 系统图标
//   - "server.rack"          → 旧版兼容格式（等同于 SF Symbol）
//   - nil                    → 默认图标 "server.rack"
// =============================================================================

import SwiftUI

/// 主机图标条目数据模型
///
/// 每个条目代表一个可选的主机图标，包含唯一标识（存储在 `Host.iconName`）、
/// 显示标签和类型标识（Asset 图片 / SF Symbol）。
///
/// 通过静态属性 `distroIcons` 和 `symbolIcons` 提供预定义图标列表。
struct HostIconEntry: Identifiable {
    /// 图标唯一标识，直接存储到 Host.iconName 字段
    /// 格式为 "asset:资源名" 或 "sf:符号名"
    let id: String

    /// 图标在选择器中的显示标签
    let label: String

    /// 是否为 Asset Catalog 图片（true = Asset 图片，false = SF Symbol）
    let isAsset: Bool

    /// Linux 发行版 logo 图标列表（来自 Asset Catalog 中的 server-logos 资源）
    static let distroIcons: [HostIconEntry] = [
        .init(id: "asset:server-ubuntu",    label: "Ubuntu",    isAsset: true),
        .init(id: "asset:server-debian",    label: "Debian",    isAsset: true),
        .init(id: "asset:server-centos",    label: "CentOS",    isAsset: true),
        .init(id: "asset:server-fedora",    label: "Fedora",    isAsset: true),
        .init(id: "asset:server-redhat",    label: "Red Hat",   isAsset: true),
        .init(id: "asset:server-alpine",    label: "Alpine",    isAsset: true),
        .init(id: "asset:server-opensuse",  label: "openSUSE",  isAsset: true),
    ]

    /// 通用 SF Symbol 图标列表（服务器角色和设备类型）
    static let symbolIcons: [HostIconEntry] = [
        .init(id: "sf:server.rack",        label: "Server",    isAsset: false),
        .init(id: "sf:desktopcomputer",    label: "Linux",     isAsset: false),
        .init(id: "sf:macbook",            label: "macOS",     isAsset: false),
        .init(id: "sf:pc",                 label: "Windows",   isAsset: false),
        .init(id: "sf:globe",              label: "Web",       isAsset: false),
        .init(id: "sf:cylinder",           label: "Database",  isAsset: false),
        .init(id: "sf:cloud",              label: "Cloud",     isAsset: false),
        .init(id: "sf:shippingbox",        label: "Container", isAsset: false),
        .init(id: "sf:network",            label: "Router",    isAsset: false),
        .init(id: "sf:externaldrive",      label: "Storage",   isAsset: false),
        .init(id: "sf:waveform.path.ecg",  label: "Monitor",   isAsset: false),
        .init(id: "sf:chevron.left.forwardslash.chevron.right", label: "Dev", isAsset: false),
    ]

    /// 从 id 中提取实际的资源名称
    ///
    /// 去除 "asset:" 或 "sf:" 前缀，返回可直接用于 `Image()` 或 `Image(systemName:)` 的名称。
    ///
    /// - Returns: 去除前缀后的资源名
    var resourceName: String {
        if isAsset {
            return String(id.dropFirst("asset:".count))
        } else {
            return String(id.dropFirst("sf:".count))
        }
    }
}

/// 主机图标渲染视图
///
/// 根据 `Host.iconName` 的前缀自动选择渲染方式：
/// - `"asset:"` 前缀 → 从 Asset Catalog 加载图片，使用高质量插值
/// - `"sf:"` 前缀 → 渲染 SF Symbol 系统图标
/// - 无前缀 → 兼容旧版数据，按 SF Symbol 处理
/// - `nil` → 显示默认图标 "server.rack"
///
/// - 关联组件：`HostRowView`、`HostEditorView`
struct HostIconView: View {
    /// 图标名称（可选），格式为 "asset:名称"、"sf:名称" 或旧版纯名称
    let iconName: String?

    /// 图标尺寸（宽高相同）
    var size: CGFloat = 18

    var body: some View {
        if let name = iconName {
            if name.hasPrefix("asset:") {
                // Asset Catalog 图片
                let assetName = String(name.dropFirst("asset:".count))
                Image(assetName)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else if name.hasPrefix("sf:") {
                // SF Symbol 系统图标
                let sfName = String(name.dropFirst("sf:".count))
                Image(systemName: sfName)
                    .font(.system(size: size * 0.75, weight: .medium))
                    .frame(width: size, height: size)
            } else {
                // 旧版兼容：无前缀时按 SF Symbol 处理
                Image(systemName: name)
                    .font(.system(size: size * 0.75, weight: .medium))
                    .frame(width: size, height: size)
            }
        } else {
            // 未设置图标时使用默认的服务器机架图标
            Image(systemName: "server.rack")
                .font(.system(size: size * 0.75, weight: .medium))
                .frame(width: size, height: size)
        }
    }
}

/// 主机图标网格选择器
///
/// 以 popover 方式弹出，显示两组图标供用户选择：
/// 1. Linux 发行版 logo（Asset 图片）
/// 2. 通用角色/设备图标（SF Symbol）
///
/// 选中图标后自动关闭弹窗，支持"清除"操作重置为默认图标。
/// 使用 6 列自适应网格布局（`LazyVGrid`）。
///
/// - 关联组件：`HostEditorView`（通过 popover 弹出）
struct HostIconPicker: View {
    /// 与外部双向绑定的选中图标标识
    @Binding var selectedIcon: String?

    /// 环境变量：用于关闭当前 popover
    @Environment(\.dismiss) private var dismiss

    /// 网格列定义：6 列自适应布局
    private let columns = [GridItem](repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 头部：标题和清除按钮
            HStack {
                Text("Choose Icon")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                // 已选图标时显示"清除"按钮
                if selectedIcon != nil {
                    Button("Clear") {
                        selectedIcon = nil
                        dismiss()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
            }

            // Linux 发行版 logo 区域
            VStack(alignment: .leading, spacing: 10) {
                Text("LINUX DISTROS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HostIconEntry.distroIcons) { icon in
                        iconButton(for: icon)
                    }
                }
            }

            Divider()
                .padding(.vertical, 2)

            // 通用 SF Symbol 图标区域
            VStack(alignment: .leading, spacing: 10) {
                Text("GENERAL")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HostIconEntry.symbolIcons) { icon in
                        iconButton(for: icon)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    /// 构建单个图标选择按钮
    ///
    /// 显示图标预览（Asset 图片或 SF Symbol）和标签文本，
    /// 选中状态时高亮背景和边框。点击后更新绑定值并关闭弹窗。
    ///
    /// - Parameter icon: 图标条目数据
    /// - Returns: 图标按钮视图
    @ViewBuilder
    private func iconButton(for icon: HostIconEntry) -> some View {
        let isSelected = selectedIcon == icon.id
        Button {
            selectedIcon = icon.id
            dismiss()
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    // 背景圆角矩形：选中时青色高亮
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isSelected ? Color.cyan.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? Color.cyan : Color.clear, lineWidth: 1.5)
                        )
                        .frame(width: 46, height: 46)

                    // 根据图标类型渲染不同内容
                    if icon.isAsset {
                        Image(icon.resourceName)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 26, height: 26)
                    } else {
                        Image(systemName: icon.resourceName)
                            .font(.system(size: 18))
                            .foregroundStyle(isSelected ? .cyan : .primary)
                    }
                }

                // 图标标签
                Text(icon.label)
                    .font(.system(size: 9))
                    .foregroundStyle(isSelected ? .cyan : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}
