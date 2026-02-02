//
//  SFTPFileListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// SFTP 远程文件列表视图
//
// 本文件实现可复用的远程文件列表组件，用于展示 SFTP 服务器上的
// 目录内容。包含面包屑路径导航栏、列头（名称/大小/权限/修改时间）
// 以及文件/文件夹行列表。
//
// 依赖关系：
// - SFTPFileEntry：远程文件条目数据模型
// - RemoteFileRowView：单行远程文件条目视图（本文件内 private）
//
// 使用场景：
// - 嵌入 SFTPBrowserView 的远程面板中
// ============================================================

import SwiftUI

/// SFTP 远程文件列表视图（可复用组件）
///
/// 展示远程 SFTP 目录的文件列表，包括面包屑路径栏、列头和文件行。
/// 通过回调闭包与父视图通信，支持目录导航、文件下载和删除操作。
///
/// 线程要求：在主线程（@MainActor）上使用。
struct SFTPFileListView: View {
    /// 当前目录下的远程文件条目数组
    let entries: [SFTPFileEntry]

    /// 当前远程目录路径（如 "/home/user/documents"）
    let currentPath: String

    /// 当前选中的文件条目 ID（双向绑定，供父视图读取和控制）
    @Binding var selectedEntryId: UUID?

    /// 目录导航回调：当用户双击目录或点击 ".." 时触发
    var onNavigate: ((SFTPFileEntry) -> Void)?

    /// 文件下载回调：当用户请求下载文件或文件夹时触发
    var onDownload: ((SFTPFileEntry) -> Void)?

    /// 文件删除回调：当用户请求删除文件或文件夹时触发
    var onDelete: ((SFTPFileEntry) -> Void)?

    /// 面包屑路径导航回调：当用户点击面包屑中的某级目录时触发
    var onPathNavigate: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // 面包屑路径导航栏
            breadcrumbPathBar

            Divider()

            // 列头行：名称、大小、权限、修改时间
            HStack(spacing: 0) {
                Text("Name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Size")
                    .frame(width: 80, alignment: .trailing)
                Text("Permissions")
                    .frame(width: 100, alignment: .trailing)
                Text("Modified")
                    .frame(width: 120, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))

            Divider()

            // 文件列表区域
            if entries.isEmpty {
                // 空目录占位视图
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text("Empty directory")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 可滚动的文件列表
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // 上级目录条目「..」（根目录时不显示），单击即可返回上级
                        if currentPath != "/" {
                            RemoteFileRowView(
                                name: "..",
                                icon: "folder.fill",
                                iconColor: .blue,
                                size: "--",
                                permissions: "",
                                modified: "",
                                isDirectory: true,
                                isSelected: false,
                                hasDoubleClick: false,
                                singleClickAction: {
                                    onNavigate?(SFTPFileEntry(name: "..", isDirectory: true))
                                }
                            )
                            Divider().padding(.leading, 40)
                        }

                        // 遍历渲染远程文件条目
                        ForEach(entries) { entry in
                            RemoteFileRowView(
                                name: entry.name,
                                icon: entry.icon,
                                iconColor: colorForEntry(entry),
                                size: entry.formattedSize,
                                permissions: entry.permissions,
                                modified: entry.modifiedDate,
                                isDirectory: entry.isDirectory,
                                isSelected: selectedEntryId == entry.id,
                                hasDoubleClick: true,
                                singleClickAction: {
                                    // 单击选中条目
                                    selectedEntryId = entry.id
                                },
                                doubleClickAction: {
                                    // 双击：目录则进入，文件则触发下载
                                    if entry.isDirectory {
                                        onNavigate?(entry)
                                    } else {
                                        onDownload?(entry)
                                    }
                                },
                                onDownload: {
                                    // 悬停下载按钮回调
                                    onDownload?(entry)
                                }
                            )
                            // 右键上下文菜单
                            .contextMenu {
                                if entry.isDirectory {
                                    // 目录：提供「打开」和「下载文件夹」选项
                                    Button {
                                        onNavigate?(entry)
                                    } label: {
                                        Label("Open", systemImage: "folder")
                                    }

                                    Button {
                                        onDownload?(entry)
                                    } label: {
                                        Label("Download Folder", systemImage: "arrow.down.circle")
                                    }
                                } else {
                                    // 文件：提供「下载」选项
                                    Button {
                                        onDownload?(entry)
                                    } label: {
                                        Label("Download", systemImage: "arrow.down.circle")
                                    }
                                }

                                Divider()

                                // 删除选项（危险操作，红色标识）
                                Button(role: .destructive) {
                                    onDelete?(entry)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }

                            // 条目之间的分隔线（最后一个条目不加）
                            if entry.id != entries.last?.id {
                                Divider().padding(.leading, 40)
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: currentPath) {
            // 路径变化时清除选中状态
            selectedEntryId = nil
        }
    }

    // MARK: - 面包屑路径栏

    /// 远程目录面包屑路径导航栏
    ///
    /// 将当前远程路径拆分为多级目录段，每段可点击跳转。
    /// 同时在右侧显示当前目录的条目数量。
    private var breadcrumbPathBar: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let segments = pathSegments
                    ForEach(segments.indices, id: \.self) { index in
                        // 目录段之间的分隔符
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8))
                                .foregroundStyle(.quaternary)
                        }

                        // 可点击的目录段按钮
                        Button {
                            let targetPath = buildPath(upTo: index, from: segments)
                            onPathNavigate?(targetPath)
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

            // 当前目录的条目数量
            Text("\(entries.count) items")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }

    /// 将远程路径拆分为目录段数组
    ///
    /// 例如 `/home/user` 会被拆分为 `["/", "home", "user"]`
    private var pathSegments: [String] {
        if currentPath == "/" { return ["/"] }
        var segments = ["/"]
        segments.append(contentsOf: currentPath.split(separator: "/").map(String.init))
        return segments
    }

    /// 根据目录段数组和索引构建完整远程路径
    ///
    /// - Parameter index: 目标目录段的索引
    /// - Parameter segments: 目录段数组
    /// - Returns: 从根目录到指定索引的完整路径字符串
    private func buildPath(upTo index: Int, from segments: [String]) -> String {
        if index == 0 { return "/" }
        return "/" + segments[1...index].joined(separator: "/")
    }

    /// 根据文件条目的图标颜色标识返回对应的 SwiftUI Color
    ///
    /// - Parameter entry: 远程文件条目
    /// - Returns: 对应的颜色值
    private func colorForEntry(_ entry: SFTPFileEntry) -> Color {
        switch entry.iconColor {
        case "blue": return .blue
        case "green": return .green
        case "orange": return .orange
        case "purple": return .purple
        case "cyan": return .cyan
        default: return .secondary
        }
    }
}

/// 远程文件行视图
///
/// 用于在远程文件列表中显示单个文件/文件夹条目，支持以下交互：
/// - 单击选中条目
/// - 双击进入目录或下载文件
/// - 悬停时显示下载按钮
/// - 右键上下文菜单
///
/// 布局从左到右：图标+名称 | （悬停时）下载按钮 | 大小 | 权限 | 修改时间
///
/// 该视图为 `private`，仅在 `SFTPFileListView` 所在文件内部使用。
private struct RemoteFileRowView: View {
    /// 文件/文件夹名称
    let name: String

    /// SF Symbols 图标名称
    let icon: String

    /// 图标颜色
    let iconColor: Color

    /// 格式化后的文件大小
    let size: String

    /// Unix 权限字符串（如 "rwxr-xr-x"）
    let permissions: String

    /// 格式化后的修改时间
    let modified: String

    /// 是否为目录
    let isDirectory: Bool

    /// 当前是否被选中
    let isSelected: Bool

    /// 是否启用双击手势（上级目录「..」行不需要双击）
    let hasDoubleClick: Bool

    /// 单击回调闭包
    var singleClickAction: (() -> Void)?

    /// 双击回调闭包（进入目录或下载文件）
    var doubleClickAction: (() -> Void)?

    /// 下载按钮回调闭包（悬停时显示）
    var onDownload: (() -> Void)?

    /// 鼠标是否悬停在当前行上
    @State private var isHovered = false

    @ViewBuilder
    var body: some View {
        // 根据是否需要双击手势选择不同的事件绑定方式
        if hasDoubleClick {
            row
                .onTapGesture(count: 2) { doubleClickAction?() }
                .onTapGesture(count: 1) { singleClickAction?() }
        } else {
            row
                .onTapGesture { singleClickAction?() }
        }
    }

    /// 文件行的实际内容布局
    ///
    /// 列布局：名称（弹性宽度）| 下载按钮（悬停可见）| 大小(80pt) | 权限(100pt) | 修改时间(120pt)
    private var row: some View {
        HStack(spacing: 0) {
            // 左侧：图标 + 文件名
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(iconColor)
                    .frame(width: 20)

                Text(name)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 悬停时显示下载按钮
            if isHovered && onDownload != nil {
                Button {
                    onDownload?()
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help(isDirectory ? "Download Folder" : "Download")
                .transition(.opacity)
                .padding(.trailing, 6)
            }

            // 文件大小列
            Text(size)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)

            // 权限列
            Text(permissions)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 100, alignment: .trailing)

            // 修改时间列
            Text(modified)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 120, alignment: .trailing)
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
