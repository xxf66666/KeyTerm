//
//  SnippetListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// =============================================================================
// 代码片段列表模块 - Snippets 功能的左侧列表视图
//
// 本文件包含以下组件：
// 1. SnippetListView  - 代码片段列表主视图（搜索、新建、右键菜单）
// 2. SnippetRowView   - 单行代码片段条目视图（图标、标题、命令预览、标签）
// 3. Notification.Name - 片段变更通知名定义
//
// 数据流：
//   SnippetRepository → snippets → filteredSnippets (搜索过滤) → List 渲染
//   选中片段 → appState.selectedSnippetId → SnippetDetailView
//   NotificationCenter (.snippetsDidChange) 双向同步列表和详情视图
// =============================================================================

import SwiftUI

/// 代码片段列表视图
///
/// 作为 Snippets 功能的左侧面板，提供片段的浏览、搜索、新建和管理功能。
/// 选中片段后通过 `AppState.selectedSnippetId` 通知右侧详情视图加载。
///
/// 主要功能：
/// - 标题栏（含新建按钮）
/// - 搜索栏（按标题、命令内容、标签过滤）
/// - 片段列表（右键菜单支持发送、复制、删除）
/// - 空状态引导
///
/// - 关联组件：`SnippetDetailView`（右侧详情面板）、`SnippetRowView`（行视图）
/// - 线程要求：SwiftUI 视图，所有状态变更在主线程
struct SnippetListView: View {
    /// 全局应用状态单例，管理选中的片段 ID
    @State private var appState = AppState.shared

    /// 从数据库加载的全部片段列表
    @State private var snippets: [Snippet] = []

    /// 是否显示删除确认弹窗
    @State private var showingDeleteAlert = false

    /// 待删除的片段（用于传递给 alert 的 presenting 参数）
    @State private var snippetToDelete: Snippet?

    /// 错误信息（非 nil 时弹出错误提示）
    @State private var errorMessage: String?

    /// 搜索框文本绑定
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            // 头部区域（标题 + 新建按钮 + 搜索栏）
            header

            Divider()

            // 列表区域：无片段且无搜索时显示空状态
            if snippets.isEmpty && searchText.isEmpty {
                emptyState
            } else {
                List(selection: Binding(
                    get: {
                        // 从 snippets 中查找当前选中的片段对象
                        snippets.first { $0.id == appState.selectedSnippetId }
                    },
                    set: { snippet in
                        // 选中片段时更新 appState 中的选中 ID
                        appState.selectedSnippetId = snippet?.id
                    }
                )) {
                    ForEach(filteredSnippets) { snippet in
                        SnippetRowView(
                            snippet: snippet,
                            isSelected: snippet.id == appState.selectedSnippetId
                        )
                        .tag(snippet)
                        .contextMenu {
                            snippetContextMenu(for: snippet)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        // 删除确认弹窗
        .alert("Delete Snippet", isPresented: $showingDeleteAlert, presenting: snippetToDelete) { snippet in
            Button("Delete", role: .destructive) {
                deleteSnippet(snippet)
            }
            Button("Cancel", role: .cancel) {}
        } message: { snippet in
            Text("Are you sure you want to delete \"\(snippet.title)\"?")
        }
        // 错误提示弹窗
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
        // 视图首次出现时加载数据
        .onAppear {
            loadSnippets()
        }
        // 监听片段变更通知（来自 DetailView 的保存/删除操作）
        .onReceive(NotificationCenter.default.publisher(for: .snippetsDidChange)) { _ in
            loadSnippets()
        }
    }

    // MARK: - 子视图

    /// 头部区域：标题图标、新建按钮和搜索栏
    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // 紫色渐变终端图标
                Image(systemName: "apple.terminal")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple, Color.purple.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("Command Snippets")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()

                // 新建片段按钮
                Button {
                    createNewSnippet()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("New Snippet")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.purple)
                        .shadow(color: Color.purple.opacity(0.3), radius: 6, y: 2)
                )
            }

            // 搜索栏
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search snippets...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                // 搜索框非空时显示清除按钮
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    /// 空状态占位视图：引导用户创建第一个代码片段
    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.purple.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "apple.terminal")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.6), Color.purple.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No Snippets")
                    .font(.system(size: 16, weight: .semibold))

                Text("Save frequently used commands for quick access")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            // 创建片段引导按钮
            Button {
                createNewSnippet()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Create Snippet")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.purple)
                    .shadow(color: Color.purple.opacity(0.3), radius: 6, y: 2)
            )
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 片段行的右键上下文菜单
    ///
    /// 提供以下操作：发送到终端、复制、删除
    /// - Parameter snippet: 被右键点击的片段对象
    @ViewBuilder
    private func snippetContextMenu(for snippet: Snippet) -> some View {
        Button {
            sendSnippetToTerminal(snippet)
        } label: {
            Label("Send to Terminal", systemImage: "paperplane")
        }

        Divider()

        Button {
            duplicateSnippet(snippet)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }

        Divider()

        Button(role: .destructive) {
            snippetToDelete = snippet
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - 计算属性

    /// 经过搜索过滤后的片段列表
    ///
    /// 当搜索框为空时返回全部片段；否则对标题、命令内容和标签
    /// 进行大小写不敏感的模糊匹配。
    private var filteredSnippets: [Snippet] {
        if searchText.isEmpty {
            return snippets
        }
        let keyword = searchText.lowercased()
        return snippets.filter { snippet in
            snippet.title.lowercased().contains(keyword) ||
            snippet.body.lowercased().contains(keyword) ||
            snippet.tags.contains { $0.lowercased().contains(keyword) }
        }
    }

    // MARK: - 操作方法

    /// 从数据库加载所有代码片段
    ///
    /// 同时检查当前选中的片段 ID 是否仍然有效，
    /// 若对应片段已被删除则清除选中状态。
    private func loadSnippets() {
        do {
            snippets = try SnippetRepository.shared.getAll()
            // 清除已不存在的选中片段
            if let selectedId = appState.selectedSnippetId,
               !snippets.contains(where: { $0.id == selectedId }) {
                appState.selectedSnippetId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load snippets: \(error.localizedDescription)")
        }
    }

    /// 创建新的代码片段
    ///
    /// 流程：
    /// 1. 创建默认标题为 "New Snippet" 的空片段
    /// 2. 保存到数据库
    /// 3. 刷新列表并自动选中新片段
    /// 4. 发送 `.snippetsDidChange` 通知
    private func createNewSnippet() {
        let newSnippet = Snippet(
            title: "New Snippet",
            body: ""
        )
        do {
            try SnippetRepository.shared.save(newSnippet)
            loadSnippets()
            // 自动选中新创建的片段
            appState.selectedSnippetId = newSnippet.id
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to create snippet: \(error.localizedDescription)")
        }
    }

    /// 删除指定代码片段
    ///
    /// 若删除的是当前选中片段，先清除选中状态。
    ///
    /// - Parameter snippet: 要删除的片段对象
    private func deleteSnippet(_ snippet: Snippet) {
        do {
            // 若删除的是当前选中片段，先清除选中状态
            if appState.selectedSnippetId == snippet.id {
                appState.selectedSnippetId = nil
            }
            try SnippetRepository.shared.delete(snippet)
            loadSnippets()
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to delete snippet: \(error.localizedDescription)")
        }
    }

    /// 复制指定代码片段（创建副本）
    ///
    /// 流程：
    /// 1. 拷贝片段数据，生成新 UUID
    /// 2. 标题追加 "(Copy)" 后缀
    /// 3. 重置时间戳和使用记录
    /// 4. 保存并自动选中新副本
    ///
    /// - Parameter snippet: 要复制的源片段
    private func duplicateSnippet(_ snippet: Snippet) {
        var copy = snippet
        copy.id = UUID()
        copy.title = "\(snippet.title) (Copy)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.lastUsedAt = nil

        do {
            try SnippetRepository.shared.save(copy)
            loadSnippets()
            // 自动选中新创建的副本
            appState.selectedSnippetId = copy.id
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to duplicate snippet: \(error.localizedDescription)")
        }
    }

    /// 将代码片段发送到当前活跃终端
    ///
    /// 流程：
    /// 1. 获取当前活跃的 SSH 会话（无会话时提示错误）
    /// 2. 更新片段的最后使用时间
    /// 3. 使用 `snippet.render(with:)` 渲染变量为实际值
    /// 4. 通过 `session.write()` 发送到终端
    ///
    /// - Parameter snippet: 要发送的片段
    private func sendSnippetToTerminal(_ snippet: Snippet) {
        guard let session = appState.currentSession else {
            errorMessage = String(localized: "No active terminal session")
            return
        }
        try? SnippetRepository.shared.updateLastUsed(snippet)
        // 渲染变量占位符并发送
        let renderedCommand = snippet.render(with: session.host)
        session.write(renderedCommand)
    }
}

// MARK: - 片段行视图

/// 代码片段列表中的单行视图
///
/// 展示片段图标、标题、命令预览（单行截断）、标签胶囊和选中指示箭头。
/// 鼠标悬停时显示浅色背景。
///
/// - 关联组件：`SnippetListView`（父视图）
struct SnippetRowView: View {
    /// 要展示的代码片段数据
    let snippet: Snippet

    /// 当前是否为选中状态（控制右侧箭头颜色）
    var isSelected: Bool = false

    /// 鼠标悬停状态，控制背景高亮
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            // 紫色终端图标
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: "terminal")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: 4) {
                // 片段标题
                Text(snippet.title)
                    .font(.system(size: 13, weight: .medium))

                // 命令内容预览（等宽字体，单行截断）
                Text(snippet.body)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            // 标签胶囊：最多显示 2 个，超出显示 "+N"
            if !snippet.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(snippet.tags.prefix(2), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.purple.opacity(0.1))
                            )
                            .foregroundStyle(.purple)
                    }
                    if snippet.tags.count > 2 {
                        Text("+\(snippet.tags.count - 2)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // 选中状态指示箭头
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.purple : Color.gray.opacity(0.4))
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
}

// MARK: - 通知名定义

/// `Notification.Name` 扩展：代码片段变更通知
///
/// 当片段被创建、修改、删除或复制时发送此通知，
/// 用于 `SnippetListView` 和 `SnippetDetailView` 之间的数据同步。
extension Notification.Name {
    /// 代码片段数据发生变更（新建/编辑/删除/复制）
    static let snippetsDidChange = Notification.Name("snippetsDidChange")
}

#Preview {
    SnippetListView()
        .frame(width: 600, height: 400)
}
