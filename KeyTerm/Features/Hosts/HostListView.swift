//
//  HostListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// =============================================================================
// 主机列表模块 - Hosts 功能的核心列表视图
//
// 本文件包含以下组件：
// 1. HostFilter      - 主机过滤枚举（全部/收藏/标签）
// 2. HostListView    - 主机列表主视图（搜索、过滤、列表、右键菜单）
// 3. FilterChip      - 可复用的过滤标签胶囊按钮
// 4. TagManagerView  - 标签管理弹窗（增删标签、颜色选择）
// 5. HostRowView     - 单行主机条目视图（图标、状态、标签、编辑按钮）
// 6. Color+Hex       - Color 扩展，支持十六进制颜色初始化
//
// 数据流：
//   HostRepository (GRDB) → allHosts → filteredHosts (搜索 + 过滤) → List 渲染
//   用户选择主机 → onChange(selectedHost) → connectToHost → AppState.createSession
// =============================================================================

import SwiftUI

/// 主机列表的过滤类型
///
/// 用于 `HostListView` 中顶部过滤栏的快速切换，
/// 决定显示哪些主机。遵循 `Hashable` 以支持与 `@State` 属性绑定比较。
enum HostFilter: Hashable {
    /// 显示所有主机
    case all
    /// 仅显示已收藏的主机
    case favorites
    /// 按指定标签名过滤主机
    case tag(String)
}

/// 主机列表视图
///
/// 作为侧边栏选择 `.allHosts` / `.group` 等 section 后的主内容区域，
/// 提供搜索、过滤、CRUD 操作及右键上下文菜单。
///
/// - 关联组件：`HostEditorView`（新建/编辑弹窗）、`TagManagerView`（标签管理弹窗）
/// - 线程要求：所有状态属性均在主线程更新（SwiftUI 视图要求）
struct HostListView: View {
    /// 当前侧边栏选中的区段，决定加载哪组主机数据
    let section: SidebarSection

    /// 全局应用状态单例，管理 SSH 会话及选中索引
    @State private var appState = AppState.shared

    /// 从数据库加载的全部主机列表（未经搜索/过滤）
    @State private var allHosts: [Host] = []

    /// 可用的标签列表，来源于 `HostTagRepository`
    @State private var availableTags: [HostTag] = []

    /// 搜索框的文本绑定，用于实时关键字过滤
    @State private var searchText = ""

    /// 当前选中的过滤条件（全部/收藏/标签）
    @State private var selectedFilter: HostFilter = .all

    /// 列表中当前选中的主机，选中后自动触发连接
    @State private var selectedHost: Host?

    /// 正在编辑的主机（非 nil 时弹出编辑器 sheet）
    @State private var editingHost: Host?

    /// 是否显示新建主机的 sheet
    @State private var showingNewHost = false

    /// 是否显示删除确认弹窗
    @State private var showingDeleteAlert = false

    /// 待删除的主机（用于传递给 alert 的 presenting 参数）
    @State private var hostToDelete: Host?

    /// 是否显示标签管理弹窗
    @State private var showingTagManager = false

    var body: some View {
        VStack(spacing: 0) {
            // 搜索栏 + 新增按钮
            searchBar

            Divider()

            // 过滤栏（全部 / 收藏 / 标签下拉菜单）
            filterBar

            Divider()

            // 主机列表：无结果时显示空状态占位视图
            if filteredHosts.isEmpty {
                emptyState
            } else {
                List(selection: $selectedHost) {
                    ForEach(filteredHosts) { host in
                        HostRowView(host: host, onEdit: {
                            editingHost = host
                        })
                        .tag(host)
                        .contextMenu {
                            hostContextMenu(for: host)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(sectionTitle)
        // 编辑已有主机的 sheet
        .sheet(item: $editingHost) { host in
            HostEditorView(host: host, availableTags: availableTags) { savedHost in
                if let saved = savedHost {
                    try? HostRepository.shared.save(saved)
                    loadHosts()
                }
            }
        }
        // 新建主机的 sheet
        .sheet(isPresented: $showingNewHost) {
            HostEditorView(host: nil, availableTags: availableTags) { savedHost in
                if let saved = savedHost {
                    try? HostRepository.shared.save(saved)
                    loadHosts()
                }
            }
        }
        // 标签管理弹窗
        .sheet(isPresented: $showingTagManager, onDismiss: {
            loadTags()
            loadHosts()
        }) {
            TagManagerView(tags: $availableTags)
        }
        // 删除确认弹窗
        .alert("Delete Host", isPresented: $showingDeleteAlert, presenting: hostToDelete) { host in
            Button("Delete", role: .destructive) {
                deleteHost(host)
            }
            Button("Cancel", role: .cancel) {}
        } message: { host in
            Text("Are you sure you want to delete \"\(host.displayName)\"? This action cannot be undone.")
        }
        // 视图首次出现时加载数据
        .onAppear {
            loadHosts()
            loadTags()
        }
        // 侧边栏区段切换时重新加载主机
        .onChange(of: section) { _, _ in
            loadHosts()
        }
        // 选中主机后自动发起连接，连接后重置选中状态
        .onChange(of: selectedHost) { _, newHost in
            if let host = newHost {
                connectToHost(host)
                selectedHost = nil
            }
        }
    }

    // MARK: - 子视图

    /// 搜索栏：包含搜索图标、文本输入框、清除按钮和新增主机按钮
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)

            TextField("Search by name or IP...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))

            // 搜索框非空时显示清除按钮
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }

            Divider()
                .frame(height: 16)

            // 新增主机按钮
            Button {
                editingHost = nil
                showingNewHost = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.cyan)
            }
            .buttonStyle(.plain)
            .help("Add Host")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    /// 过滤栏：快速过滤胶囊（全部 / 收藏）+ 标签下拉菜单
    private var filterBar: some View {
        HStack(spacing: 8) {
            // 快速过滤按钮：全部
            FilterChip(
                title: String(localized: "All"),
                icon: "square.grid.2x2",
                isSelected: selectedFilter == .all
            ) {
                selectedFilter = .all
            }

            // 快速过滤按钮：收藏
            FilterChip(
                title: String(localized: "Favorites"),
                icon: "star.fill",
                isSelected: selectedFilter == .favorites,
                accentColor: .yellow
            ) {
                selectedFilter = .favorites
            }

            Divider()
                .frame(height: 16)

            // 标签下拉菜单：列出所有可用标签，带颜色圆点和选中标记
            Menu {
                Button {
                    selectedFilter = .all
                } label: {
                    HStack {
                        Text("All Tags")
                        if case .all = selectedFilter {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !availableTags.isEmpty {
                    Divider()

                    ForEach(availableTags) { tag in
                        Button {
                            selectedFilter = .tag(tag.name)
                        } label: {
                            HStack {
                                Circle()
                                    .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                                    .frame(width: 8, height: 8)
                                Text(tag.name)
                                if case .tag(let name) = selectedFilter, name == tag.name {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                Divider()

                // 管理标签入口
                Button {
                    showingTagManager = true
                } label: {
                    Label("Manage Tags...", systemImage: "gear")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "tag.fill")
                        .font(.system(size: 10))
                    Text(selectedTagLabel)
                        .font(.system(size: 11))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isTagSelected ? selectedTagColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isTagSelected ? selectedTagColor.opacity(0.5) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(isTagSelected ? selectedTagColor : .secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
    }

    /// 标签下拉菜单的显示文本：选中标签时显示标签名，否则显示"Tags"
    private var selectedTagLabel: String {
        if case .tag(let name) = selectedFilter {
            return name
        }
        return String(localized: "Tags")
    }

    /// 是否有标签被选中作为过滤条件
    private var isTagSelected: Bool {
        if case .tag = selectedFilter {
            return true
        }
        return false
    }

    /// 当前选中标签的颜色，用于高亮标签下拉按钮
    private var selectedTagColor: Color {
        if case .tag(let name) = selectedFilter,
           let tag = availableTags.first(where: { $0.name == name }),
           let hex = tag.colorHex {
            return Color(hex: hex) ?? .cyan
        }
        return .cyan
    }

    /// 空状态占位视图：根据当前过滤条件和搜索状态显示不同的提示信息
    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.cyan.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: emptyStateIcon)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.6), Color.cyan.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text(emptyStateTitle)
                    .font(.system(size: 16, weight: .semibold))

                Text(emptyStateMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            // 仅在"全部"过滤且无搜索时显示"添加主机"按钮
            if selectedFilter == .all && searchText.isEmpty {
                Button {
                    showingNewHost = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Host")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan)
                        .shadow(color: Color.cyan.opacity(0.3), radius: 6, y: 2)
                )
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - 计算属性

    /// 根据侧边栏区段返回导航栏标题
    private var sectionTitle: String {
        switch section {
        case .group:
            return String(localized: "Group")
        case .allHosts:
            return String(localized: "All Hosts")
        case .keys:
            return String(localized: "SSH Keys")
        case .snippets:
            return String(localized: "Snippets")
        case .recordings:
            return String(localized: "Recordings")
        case .sftp:
            return String(localized: "SFTP")
        }
    }

    /// 经过过滤和搜索后的主机列表
    ///
    /// 过滤流程：
    /// 1. 根据 `selectedFilter` 筛选（收藏 / 标签）
    /// 2. 根据 `searchText` 对别名、主机名、用户名、标签、备注、端口进行模糊匹配
    private var filteredHosts: [Host] {
        var result = allHosts

        // 第一步：应用过滤条件
        switch selectedFilter {
        case .all:
            break
        case .favorites:
            result = result.filter { $0.isFavorite }
        case .tag(let tagName):
            result = result.filter { $0.tags.contains(tagName) }
        }

        // 第二步：应用搜索关键字（大小写不敏感）
        if !searchText.isEmpty {
            let keyword = searchText.lowercased()
            result = result.filter { host in
                host.alias.lowercased().contains(keyword) ||
                host.hostname.lowercased().contains(keyword) ||
                (host.user?.lowercased().contains(keyword) ?? false) ||
                host.tags.contains { $0.lowercased().contains(keyword) } ||
                (host.notes?.lowercased().contains(keyword) ?? false) ||
                String(host.port).contains(keyword)
            }
        }

        return result
    }

    /// 空状态图标：根据当前过滤条件返回不同的 SF Symbol 名称
    private var emptyStateIcon: String {
        switch selectedFilter {
        case .all: return "server.rack"
        case .favorites: return "star"
        case .tag: return "tag"
        }
    }

    /// 空状态标题文本
    private var emptyStateTitle: String {
        if !searchText.isEmpty {
            return String(localized: "No Results")
        }
        switch selectedFilter {
        case .all: return String(localized: "No Hosts")
        case .favorites: return String(localized: "No Favorites")
        case .tag(let name): return String(localized: "No \(name) Hosts")
        }
    }

    /// 空状态描述文本
    private var emptyStateMessage: String {
        if !searchText.isEmpty {
            return String(localized: "Try a different search term")
        }
        switch selectedFilter {
        case .all: return String(localized: "Add your first host to get started")
        case .favorites: return String(localized: "Star hosts to add them to favorites")
        case .tag: return String(localized: "No hosts have this tag")
        }
    }

    /// 主机行的右键上下文菜单
    ///
    /// 提供以下操作：连接、收藏/取消收藏、编辑、删除
    /// - Parameter host: 被右键点击的主机对象
    @ViewBuilder
    private func hostContextMenu(for host: Host) -> some View {
        Button {
            connectToHost(host)
        } label: {
            Label("Connect", systemImage: "link")
        }

        Divider()

        Button {
            toggleFavorite(host)
        } label: {
            Label(
                host.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: host.isFavorite ? "star.slash" : "star"
            )
        }

        Divider()

        Button {
            editingHost = host
        } label: {
            Label("Edit", systemImage: "pencil")
        }

        Button(role: .destructive) {
            hostToDelete = host
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - 操作方法

    /// 从数据库加载主机列表
    ///
    /// 根据当前侧边栏区段类型，调用不同的 Repository 方法：
    /// - `.group(id)`: 按分组 ID 加载
    /// - `.allHosts`: 加载全部主机
    /// - 其他区段: 返回空列表
    private func loadHosts() {
        do {
            switch section {
            case .group(let id):
                allHosts = try HostRepository.shared.getByGroup(groupId: id)
            case .allHosts:
                allHosts = try HostRepository.shared.getAll()
            case .keys:
                allHosts = []
            case .snippets:
                allHosts = []
            case .recordings:
                allHosts = []
            case .sftp:
                allHosts = []
            }
        } catch {
            print("Failed to load hosts: \(error)")
            allHosts = []
        }
    }

    /// 从数据库加载所有可用标签
    private func loadTags() {
        do {
            availableTags = try HostTagRepository.shared.getAll()
        } catch {
            print("Failed to load tags: \(error)")
            availableTags = []
        }

        if case .tag(let name) = selectedFilter,
           !availableTags.contains(where: { $0.name == name }) {
            selectedFilter = .all
        }
    }

    /// 连接到指定主机
    ///
    /// 流程：
    /// 1. 如果该主机已有活跃会话，直接切换到该会话
    /// 2. 否则通过 `AppState.createSessionIfValid` 创建新会话
    /// 3. 创建成功后更新主机的最后连接时间和状态
    ///
    /// - Parameter host: 要连接的目标主机
    private func connectToHost(_ host: Host) {
        // 检查是否已有该主机的活跃会话
        if let index = appState.sessions.firstIndex(where: { $0.host.id == host.id }) {
            appState.selectedSessionIndex = index
            return
        }

        // 创建新会话并更新连接状态
        if appState.createSessionIfValid(for: host) != nil {
            try? HostRepository.shared.updateLastConnected(host, status: .success)
        }
    }

    /// 切换主机的收藏状态
    ///
    /// - Parameter host: 要切换收藏状态的主机
    private func toggleFavorite(_ host: Host) {
        try? HostRepository.shared.toggleFavorite(host)
        loadHosts()
    }

    /// 删除指定主机
    ///
    /// - Parameter host: 要删除的主机
    private func deleteHost(_ host: Host) {
        try? HostRepository.shared.delete(host)
        loadHosts()
    }
}

// MARK: - 过滤胶囊按钮

/// 可复用的过滤胶囊按钮组件
///
/// 用于 `HostListView` 过滤栏中的快速过滤选项（如"全部"、"收藏"），
/// 选中状态下显示强调色背景和边框。
struct FilterChip: View {
    /// 按钮显示文本
    let title: String

    /// 可选的 SF Symbol 图标名称
    var icon: String? = nil

    /// 当前是否为选中状态
    let isSelected: Bool

    /// 强调色，默认为青色
    var accentColor: Color = .cyan

    /// 点击回调
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 9))
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? accentColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(isSelected ? accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 标签管理视图

/// 标签管理弹窗视图
///
/// 提供标签的增删操作，包含颜色选择器和标签名输入。
/// 通过 `@Binding` 双向绑定外部标签列表，确保变更即时同步。
///
/// - 关联组件：`HostListView`（通过 sheet 弹出）
struct TagManagerView: View {
    /// 与外部双向绑定的标签列表
    @Binding var tags: [HostTag]

    /// 环境变量：用于关闭当前 sheet
    @Environment(\.dismiss) private var dismiss

    /// 新标签名称输入
    @State private var newTagName = ""

    /// 新标签选中的颜色（十六进制），默认绿色
    @State private var selectedColor = "#22C55E"

    /// 可选颜色列表（红、琥珀、绿、蓝、紫、粉、灰）
    private let colorOptions = [
        "#EF4444", // 红色
        "#F59E0B", // 琥珀色
        "#22C55E", // 绿色
        "#3B82F6", // 蓝色
        "#8B5CF6", // 紫色
        "#EC4899", // 粉色
        "#6B7280", // 灰色
    ]

    var body: some View {
        VStack(spacing: 0) {
            // 头部：标题和完成按钮
            HStack {
                Text("Manage Tags")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.cyan)
            }
            .padding()

            Divider()

            // 新增标签区域：颜色选择 + 名称输入 + 添加按钮
            VStack(alignment: .leading, spacing: 12) {
                Text("ADD NEW TAG")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                HStack(spacing: 10) {
                    // 颜色圆点选择器：点击切换选中颜色
                    HStack(spacing: 4) {
                        ForEach(colorOptions, id: \.self) { color in
                            Circle()
                                .fill(Color(hex: color) ?? .gray)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .strokeBorder(selectedColor == color ? Color.white : Color.clear, lineWidth: 2)
                                )
                                .onTapGesture {
                                    selectedColor = color
                                }
                        }
                    }

                    TextField("Tag name", text: $newTagName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )

                    Button {
                        addTag()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.cyan)
                    }
                    .buttonStyle(.plain)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding()

            Divider()

            // 已有标签列表：显示颜色圆点、名称和删除按钮
            if tags.isEmpty {
                VStack(spacing: 8) {
                    Text("No Tags")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Add tags to organize your hosts")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(tags) { tag in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                                .frame(width: 12, height: 12)

                            Text(tag.name)
                                .font(.system(size: 13))

                            Spacer()

                            Button {
                                deleteTag(tag)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 400, height: 400)
    }

    /// 添加新标签
    ///
    /// 流程：
    /// 1. 去除首尾空格，检查名称非空
    /// 2. 获取下一个排序序号
    /// 3. 创建 `HostTag` 并保存到数据库
    /// 4. 刷新标签列表，清空输入框
    private func addTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }

        do {
            let order = try HostTagRepository.shared.nextOrder()
            let tag = HostTag(name: name, colorHex: selectedColor, order: order)
            try HostTagRepository.shared.save(tag)
            tags = try HostTagRepository.shared.getAll()
            newTagName = ""
        } catch {
            print("Failed to add tag: \(error)")
        }
    }

    /// 删除指定标签
    ///
    /// - Parameter tag: 要删除的标签对象
    private func deleteTag(_ tag: HostTag) {
        do {
            try HostTagRepository.shared.delete(tag)
            tags = try HostTagRepository.shared.getAll()
        } catch {
            print("Failed to delete tag: \(error)")
        }
    }
}

// MARK: - 主机行视图

/// 主机列表中的单行视图
///
/// 展示主机图标（含状态指示灯）、名称、连接字符串、标签胶囊，
/// 鼠标悬停时显示编辑按钮。
///
/// - 关联组件：`HostIconView`（图标渲染）、`HostListView`（父视图）
struct HostRowView: View {
    /// 要展示的主机数据
    let host: Host

    /// 编辑按钮点击回调
    var onEdit: (() -> Void)?

    /// 鼠标悬停状态，控制编辑按钮的显隐
    @State private var isHovering = false

    /// 判断图标是否为 Asset 图片（以 "asset:" 前缀标识）
    private var isAssetIcon: Bool {
        host.iconName?.hasPrefix("asset:") == true
    }

    var body: some View {
        HStack(spacing: 12) {
            // 主机图标 + 右下角状态指示灯
            ZStack(alignment: .bottomTrailing) {
                // Asset 图标直接渲染，SF Symbol 图标加背景圆角矩形
                if isAssetIcon {
                    HostIconView(iconName: host.iconName, size: 28)
                        .frame(width: 34, height: 34)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .frame(width: 34, height: 34)

                        HostIconView(iconName: host.iconName, size: 20)
                            .foregroundStyle(.primary.opacity(0.7))
                    }
                }

                // 状态指示灯（绿色=成功，红色=失败，灰色=未知）
                ZStack {
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: 10, height: 10)
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                }
                .offset(x: 2, y: 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    /// 主机显示名称（优先使用别名）
                    Text(host.displayName)
                        .font(.system(size: 13, weight: .medium))

                    // 收藏星标
                    if host.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow)
                    }
                }

                /// 连接字符串（user@host:port 格式）
                Text(host.connectionString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // 标签胶囊：最多显示 2 个，超出显示 "+N"
            if !host.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(host.tags.prefix(2), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(Color.cyan.opacity(0.15))
                            )
                            .foregroundStyle(Color.cyan.opacity(0.9))
                    }
                    if host.tags.count > 2 {
                        Text("+\(host.tags.count - 2)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            // 鼠标悬停时显示编辑按钮
            if isHovering {
                Button {
                    onEdit?()
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.cyan.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("Edit Host")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color(nsColor: .controlBackgroundColor).opacity(0.5) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    /// 根据主机最后连接状态返回指示灯颜色
    private var statusColor: Color {
        switch host.lastStatus {
        case .success:
            return Color(red: 0.2, green: 0.9, blue: 0.6)     // 绿色：连接成功
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3)     // 红色：连接失败
        case nil:
            return Color.secondary.opacity(0.5)                // 灰色：从未连接
        }
    }
}

// MARK: - Color 十六进制扩展

/// `Color` 扩展：支持从十六进制字符串初始化颜色
///
/// 支持 `#RRGGBB` 和 `RRGGBB` 两种格式，自动去除 `#` 前缀和首尾空白。
///
/// 用法：`Color(hex: "#22C55E")` 或 `Color(hex: "3B82F6")`
extension Color {
    /// 从十六进制颜色字符串创建 Color 实例
    ///
    /// - Parameter hex: 十六进制颜色字符串（如 "#FF0000" 或 "FF0000"）
    /// - Returns: 对应的 Color 实例；格式无效时返回 nil
    init?(hex: String) {
        // 去除空白字符和 # 前缀
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        // 将十六进制字符串解析为 UInt64
        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }

        // 提取 RGB 各分量并归一化到 0.0 ~ 1.0
        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0

        self.init(red: r, green: g, blue: b)
    }
}
