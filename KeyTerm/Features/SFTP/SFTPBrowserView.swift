//
//  SFTPBrowserView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// SFTP 双面板文件浏览器视图
//
// 本文件实现 SFTP 文件浏览器的核心视图，采用左右分栏布局：
// - 左侧面板：本地文件系统浏览器，支持目录导航、面包屑路径栏
// - 右侧面板：远程 SFTP 服务器文件浏览器，支持上传/下载/删除/新建文件夹
//
// 依赖关系：
// - SFTPController：控制 SFTP 连接、文件操作（上传/下载/删除/创建目录）
// - SFTPFileListView：远程文件列表子视图
// - LocalFileBrowserHelper：本地文件系统操作辅助工具
// - LocalFileEntry：本地文件条目数据模型
// ============================================================

import SwiftUI

/// SFTP 双面板文件浏览器视图（本地 + 远程）
///
/// 提供左右分栏的文件管理界面，左侧显示本地文件系统，右侧显示远程 SFTP 服务器目录。
/// 用户可以通过拖拽或按钮在本地和远程之间传输文件。
///
/// 主要功能：
/// - 本地文件浏览与目录导航
/// - 远程文件浏览与目录导航
/// - 文件/文件夹上传（本地 -> 远程）
/// - 文件/文件夹下载（远程 -> 本地）
/// - 远程文件夹创建与文件删除
struct SFTPBrowserView: View {
    /// SFTP 控制器，管理 SFTP 连接和文件操作
    let controller: SFTPController

    /// 当前本地浏览路径，默认为用户主目录
    @State private var localPath: URL = FileManager.default.homeDirectoryForCurrentUser

    /// 本地目录中的文件条目列表
    @State private var localEntries: [LocalFileEntry] = []

    /// 是否显示新建文件夹对话框
    @State private var showNewFolderAlert = false

    /// 新建文件夹的名称输入
    @State private var newFolderName = ""

    /// 本地面板中当前选中的文件条目 ID
    @State private var selectedLocalId: UUID?

    /// 远程面板中当前选中的文件条目 ID
    @State private var selectedRemoteId: UUID?

    /// 待删除的远程文件条目（用于确认对话框）
    @State private var entryToDelete: SFTPFileEntry?

    /// 是否显示删除确认对话框
    @State private var showDeleteConfirm = false

    var body: some View {
        HSplitView {
            // 左侧面板：本地文件浏览器
            localPanel
                .frame(minWidth: 300)

            // 右侧面板：远程 SFTP 文件浏览器
            remotePanel
                .frame(minWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            // 视图首次出现时加载本地目录内容
            refreshLocal()
        }
        // 新建远程文件夹对话框
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                guard !newFolderName.isEmpty else { return }
                // 拼接远程路径并创建目录
                let path = controller.joinPath(controller.currentPath, newFolderName)
                controller.mkdir(path)
                newFolderName = ""
            }
            Button("Cancel", role: .cancel) {
                newFolderName = ""
            }
        } message: {
            Text("Enter a name for the new folder")
        }
        // 删除确认对话框
        .alert("Confirm Delete", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                if let entry = entryToDelete {
                    // 拼接远程完整路径并执行删除
                    let path = controller.joinPath(controller.currentPath, entry.name)
                    controller.remove(path, isDirectory: entry.isDirectory)
                    selectedRemoteId = nil
                }
                entryToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                entryToDelete = nil
            }
        } message: {
            if let entry = entryToDelete {
                Text("Are you sure you want to delete \"\(entry.name)\"?")
            }
        }
    }

    // MARK: - 本地面板

    /// 本地文件浏览面板
    ///
    /// 包含以下区域：
    /// 1. 顶部工具栏：显示 "Local" 标题、返回上级目录按钮、刷新按钮
    /// 2. 面包屑路径栏：显示当前路径的各级目录，可点击跳转
    /// 3. 文件列表：以列表形式显示本地文件和文件夹
    private var localPanel: some View {
        VStack(spacing: 0) {
            // 顶部工具栏：标题 + 返回上级 + 刷新按钮
            HStack(spacing: 8) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 12))
                    .foregroundStyle(.blue)
                Text("Local")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                // 返回上级目录按钮
                Button {
                    localPath = localPath.deletingLastPathComponent()
                    refreshLocal()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("Go to Parent Directory")

                // 刷新当前目录按钮
                Button {
                    refreshLocal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // 面包屑路径导航栏
            localBreadcrumbBar

            Divider()

            // 本地文件列表（可滚动）
            ScrollView {
                LazyVStack(spacing: 0) {
                    // 上级目录条目「..」，单击即可返回上级
                    LocalFileRowView(
                        name: "..",
                        icon: "folder.fill",
                        iconColor: .blue,
                        size: "--",
                        date: "",
                        isDirectory: true,
                        isSelected: false,
                        hasDoubleClick: false,
                        singleClickAction: {
                            localPath = localPath.deletingLastPathComponent()
                            refreshLocal()
                        }
                    )
                    Divider().padding(.leading, 40)

                    // 遍历渲染本地文件条目
                    ForEach(localEntries) { entry in
                        LocalFileRowView(
                            name: entry.name,
                            icon: entry.icon,
                            iconColor: entry.isDirectory ? .blue : .secondary,
                            size: entry.formattedSize,
                            date: entry.formattedDate,
                            isDirectory: entry.isDirectory,
                            isSelected: selectedLocalId == entry.id,
                            hasDoubleClick: true,
                            singleClickAction: {
                                // 单击选中条目
                                selectedLocalId = entry.id
                            },
                            doubleClickAction: {
                                // 双击进入子目录
                                if entry.isDirectory {
                                    localPath = entry.url
                                    refreshLocal()
                                }
                            },
                            onUpload: {
                                // 上传当前文件/文件夹到远程当前目录
                                let remoteDest = controller.joinPath(controller.currentPath, entry.name)
                                controller.upload(localPath: entry.url.path, remotePath: remoteDest, isDirectory: entry.isDirectory)
                            }
                        )
                        // 右键上下文菜单：上传到远程
                        .contextMenu {
                            Button {
                                let remoteDest = controller.joinPath(controller.currentPath, entry.name)
                                controller.upload(localPath: entry.url.path, remotePath: remoteDest, isDirectory: entry.isDirectory)
                            } label: {
                                Label(
                                    entry.isDirectory ? "Upload Folder to Remote" : "Upload to Remote",
                                    systemImage: "arrow.up.circle"
                                )
                            }
                        }

                        // 条目之间的分隔线（最后一个条目不加）
                        if entry.id != localEntries.last?.id {
                            Divider().padding(.leading, 40)
                        }
                    }
                }
            }
        }
        .onChange(of: localPath) {
            // 路径变化时清除选中状态
            selectedLocalId = nil
        }
    }

    // MARK: - 远程面板

    /// 远程 SFTP 文件浏览面板
    ///
    /// 包含以下区域：
    /// 1. 顶部工具栏：显示 "Remote" 标题、主机名、上传/新建文件夹/删除/返回上级/刷新按钮
    /// 2. 远程文件列表：由 `SFTPFileListView` 负责渲染，含面包屑路径栏和列头
    private var remotePanel: some View {
        VStack(spacing: 0) {
            // 顶部工具栏
            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                    .font(.system(size: 12))
                    .foregroundStyle(.teal)
                Text("Remote")
                    .font(.system(size: 13, weight: .semibold))

                // 显示当前连接的主机名
                Text(controller.host.hostname)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)

                Spacer()

                // 上传按钮：通过系统文件选择面板选择本地文件/文件夹并上传
                Button {
                    if let url = LocalFileBrowserHelper.selectItemForUpload() {
                        let isDir = LocalFileBrowserHelper.isDirectory(url)
                        let remoteDest = controller.joinPath(controller.currentPath, url.lastPathComponent)
                        controller.upload(localPath: url.path, remotePath: remoteDest, isDirectory: isDir)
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
                .help("Upload file or folder to current remote directory")

                // 新建远程文件夹按钮
                Button {
                    newFolderName = ""
                    showNewFolderAlert = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 10))
                        Text("New Folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.teal.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
                .help("Create new folder in current remote directory")

                // 删除选中的远程文件/文件夹按钮
                Button {
                    if let entry = selectedRemoteEntry {
                        entryToDelete = entry
                        showDeleteConfirm = true
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                        Text("Delete")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(selectedRemoteId != nil ? .red : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selectedRemoteId != nil ? Color.red.opacity(0.1) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .help("Delete selected item")
                .disabled(selectedRemoteId == nil)

                // 返回上级远程目录按钮
                Button {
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

                // 刷新远程目录按钮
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

            // 远程文件列表视图（含面包屑路径栏、列头、文件行）
            SFTPFileListView(
                entries: controller.entries,
                currentPath: controller.currentPath,
                selectedEntryId: $selectedRemoteId,
                onNavigate: { entry in
                    // 导航回调：双击目录进入子目录或返回上级
                    if entry.name == ".." {
                        let parent = (controller.currentPath as NSString).deletingLastPathComponent
                        controller.changeDirectory(parent)
                    } else {
                        controller.changeDirectory(controller.joinPath(controller.currentPath, entry.name))
                    }
                },
                onDownload: { entry in
                    // 下载回调：弹出系统目录选择面板，选择本地保存位置后下载
                    if let destDir = LocalFileBrowserHelper.selectDownloadDirectory() {
                        let remoteSrc = controller.joinPath(controller.currentPath, entry.name)
                        let localDest = destDir.appendingPathComponent(entry.name).path
                        controller.download(remotePath: remoteSrc, localPath: localDest, isDirectory: entry.isDirectory)
                    }
                },
                onDelete: { entry in
                    // 删除回调：设置待删除条目并弹出确认对话框
                    entryToDelete = entry
                    showDeleteConfirm = true
                },
                onPathNavigate: { path in
                    // 面包屑路径点击回调：直接切换到指定路径
                    controller.changeDirectory(path)
                }
            )
        }
    }

    // MARK: - 本地面包屑路径栏

    /// 本地文件浏览器的面包屑路径导航栏
    ///
    /// 将当前路径拆分为多级目录段，每个目录段可点击跳转到对应路径。
    /// 当前目录（最后一段）高亮显示，其余目录段以次要颜色显示。
    private var localBreadcrumbBar: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let segments = localPathSegments
                    ForEach(segments.indices, id: \.self) { index in
                        // 目录段之间的分隔符
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8))
                                .foregroundStyle(.quaternary)
                        }

                        // 可点击的目录段按钮
                        Button {
                            let targetPath = buildLocalPath(upTo: index, from: segments)
                            localPath = URL(fileURLWithPath: targetPath)
                            refreshLocal()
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
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
    }

    /// 将本地路径拆分为目录段数组
    ///
    /// 例如 `/Users/xxf/Documents` 会被拆分为 `["/", "Users", "xxf", "Documents"]`
    private var localPathSegments: [String] {
        let path = localPath.path
        if path == "/" { return ["/"] }
        var segments = ["/"]
        segments.append(contentsOf: path.split(separator: "/").map(String.init))
        return segments
    }

    /// 根据目录段数组和索引构建完整路径
    ///
    /// - Parameter index: 目标目录段的索引
    /// - Parameter segments: 目录段数组
    /// - Returns: 从根目录到指定索引的完整路径字符串
    private func buildLocalPath(upTo index: Int, from segments: [String]) -> String {
        if index == 0 { return "/" }
        return "/" + segments[1...index].joined(separator: "/")
    }

    // MARK: - 辅助方法

    /// 获取远程面板中当前选中的文件条目
    ///
    /// 根据 `selectedRemoteId` 在控制器的条目列表中查找对应条目。
    /// - Returns: 选中的远程文件条目，未选中时返回 nil
    private var selectedRemoteEntry: SFTPFileEntry? {
        guard let id = selectedRemoteId else { return nil }
        return controller.entries.first { $0.id == id }
    }

    /// 刷新本地目录内容
    ///
    /// 调用 `LocalFileBrowserHelper.listDirectory` 重新读取当前本地路径下的文件列表。
    private func refreshLocal() {
        localEntries = LocalFileBrowserHelper.listDirectory(localPath)
    }
}

/// 本地文件行视图
///
/// 用于在本地文件面板中显示单个文件/文件夹条目，支持以下交互：
/// - 单击选中条目
/// - 双击进入目录（文件夹）
/// - 悬停时显示上传按钮
/// - 右键上下文菜单
///
/// 该视图为 `private`，仅在 `SFTPBrowserView` 内部使用。
private struct LocalFileRowView: View {
    /// 文件/文件夹名称
    let name: String

    /// SF Symbols 图标名称
    let icon: String

    /// 图标颜色
    let iconColor: Color

    /// 格式化后的文件大小（目录显示 "--"）
    let size: String

    /// 格式化后的修改日期
    let date: String

    /// 是否为目录
    let isDirectory: Bool

    /// 当前是否被选中
    let isSelected: Bool

    /// 是否启用双击手势（上级目录「..」行不需要双击）
    let hasDoubleClick: Bool

    /// 单击回调闭包
    var singleClickAction: (() -> Void)?

    /// 双击回调闭包（进入子目录）
    var doubleClickAction: (() -> Void)?

    /// 上传按钮回调闭包（悬停时显示）
    var onUpload: (() -> Void)?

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
    /// 从左到右依次为：图标、文件名、（悬停时）上传按钮、文件大小、修改日期
    private var row: some View {
        HStack(spacing: 8) {
            // 文件类型图标
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(iconColor)
                .frame(width: 20)

            // 文件名（等宽字体）
            Text(name)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)

            Spacer()

            // 悬停时显示上传到远程的快捷按钮
            if isHovered && onUpload != nil {
                Button {
                    onUpload?()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help(isDirectory ? "Upload Folder to Remote" : "Upload to Remote")
                .transition(.opacity)
            }

            // 文件大小
            Text(size)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)

            // 修改日期
            Text(date)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 100, alignment: .trailing)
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
