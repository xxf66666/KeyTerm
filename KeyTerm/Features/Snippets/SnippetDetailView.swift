//
//  SnippetDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// =============================================================================
// 代码片段详情模块 - Snippets 功能的详情/编辑视图
//
// 本文件包含以下组件：
// 1. SnippetDetailView       - 代码片段详情主视图（编辑、预览、发送到终端）
// 2. SnippetEmptyDetailView  - 未选中片段时的占位视图
//
// 数据流：
//   snippetId (UUID) → loadSnippet() → 表单字段 (@State)
//   saveSnippet() → SnippetRepository → NotificationCenter 通知刷新列表
//   sendToTerminal() → snippet.render(with:) → session.write()
//
// 本视图采用卡片式布局，包含标题卡、命令编辑卡、终端预览卡、
// 组织管理卡和元信息卡五个区域。
// =============================================================================

import SwiftUI

/// 代码片段详情视图
///
/// 作为 Snippets 功能的右侧详情面板，提供代码片段的完整编辑、预览和操作功能。
/// 支持内联编辑（无需弹窗），修改后通过底栏"Save"按钮保存。
///
/// 主要功能：
/// - 编辑标题、命令内容、文件夹、标签
/// - 终端风格的命令预览（带行号、语法高亮）
/// - 一键发送到当前活跃终端
/// - 复制、复制到剪贴板、删除
///
/// - 关联组件：`SnippetListView`（选中片段后显示本视图）、`DetailCard`（卡片容器）
/// - 线程要求：SwiftUI 视图，所有状态变更在主线程
struct SnippetDetailView: View {
    /// 要显示/编辑的代码片段 ID
    let snippetId: UUID

    /// 删除回调（删除成功后通知父视图更新选中状态）
    var onDelete: (() -> Void)?

    /// 保存成功回调
    var onSaved: (() -> Void)?

    /// 从数据库加载的代码片段对象
    @State private var snippet: Snippet?

    // MARK: - 可编辑字段

    /// 片段标题
    @State private var title = ""

    /// 片段命令内容
    @State private var snippetBody = ""

    /// 所属文件夹（可选）
    @State private var folder = ""

    /// 标签输入（逗号分隔的字符串）
    @State private var tagsInput = ""

    // MARK: - UI 状态

    /// 是否有未保存的更改
    @State private var hasChanges = false

    /// 是否显示删除确认弹窗
    @State private var showDeleteAlert = false

    /// 保存成功 toast 是否可见
    @State private var showSavedToast = false

    /// 错误信息（非 nil 时弹出错误提示）
    @State private var errorMessage: String?

    /// 预览区域"已复制"状态标记
    @State private var copiedPreview = false

    var body: some View {
        Group {
            if snippet != nil {
                editorContent
            } else {
                // 加载中显示进度指示器
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadSnippet() }
        // 外部切换 snippetId 时重新加载数据
        .onChange(of: snippetId) { _, _ in loadSnippet() }
        // 删除确认弹窗
        .alert("Delete Snippet", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete \"\(snippet?.title ?? "this snippet")\"?")
        }
        // 错误提示弹窗
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - 编辑器主内容

    /// 编辑器主内容区域：滚动视图包含各卡片 + 底部操作栏
    private var editorContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    // 头部区域（图标、标题、保存状态）
                    headerSection

                    VStack(spacing: 16) {
                        // 标题编辑卡
                        titleCard

                        // 命令编辑卡（含变量工具栏）
                        commandCard

                        // 终端预览卡（命令非空时显示）
                        if !snippetBody.trimmingCharacters(in: .whitespaces).isEmpty {
                            previewCard
                        }

                        // 组织管理卡（文件夹 + 标签）
                        organizationCard

                        // 元信息卡（创建/更新/最后使用时间）
                        if let snippet = snippet {
                            metaInfoCard(snippet)
                        }
                    }
                    .padding(24)
                }
            }

            Divider()

            // 底部操作栏（发送、复制、删除、保存）
            bottomBar
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
        // 监听所有可编辑字段的变更
        .onChange(of: title) { _, _ in hasChanges = true }
        .onChange(of: snippetBody) { _, _ in hasChanges = true }
        .onChange(of: folder) { _, _ in hasChanges = true }
        .onChange(of: tagsInput) { _, _ in hasChanges = true }
    }

    // MARK: - 头部区域

    /// 头部区域：紫色圆形图标 + 标题（含未保存标记） + 类型徽章
    private var headerSection: some View {
        VStack(spacing: 16) {
            // 圆形终端图标
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.2), Color.purple.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)

                Circle()
                    .stroke(Color.purple.opacity(0.3), lineWidth: 1.5)
                    .frame(width: 72, height: 72)

                Image(systemName: "terminal")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    // 标题文本（空标题时显示占位文字）
                    Text(title.isEmpty ? "Untitled Snippet" : title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(title.isEmpty ? .secondary : .primary)

                    // 未保存更改的橙色圆点指示器
                    if hasChanges {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .help("Unsaved changes")
                    }

                    // 保存成功的绿色 toast
                    if showSavedToast {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                            Text("Saved")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                    }
                }

                // 类型徽章
                Text("Command Snippet")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.purple)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.purple.opacity(0.12))
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - 标题卡

    /// 标题编辑卡片
    private var titleCard: some View {
        DetailCard(title: "Title", icon: "character.cursor.ibeam", color: .purple) {
            TextField("e.g., Restart Nginx, Deploy App, Check Logs", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
        }
    }

    // MARK: - 命令编辑卡

    /// 命令编辑卡片：包含变量快捷工具栏、命令编辑区域和提示栏
    private var commandCard: some View {
        DetailCard(title: "Command", icon: "chevron.left.forwardslash.chevron.right", color: .purple) {
            VStack(spacing: 0) {
                // 变量快捷工具栏
                HStack(spacing: 8) {
                    // 常用变量快捷按钮（水平滚动）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(variableOptions, id: \.variable) { opt in
                                Button {
                                    insertVariable(opt.variable)
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(opt.variable)
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    }
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(Color.purple.opacity(0.1))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(opt.description)
                            }
                        }
                    }

                    Spacer()

                    // 更多变量下拉菜单
                    variableMenu
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))

                Divider()

                // 命令编辑区域（TextEditor + 占位文本）
                ZStack(alignment: .topLeading) {
                    // 空内容时显示占位提示
                    if snippetBody.isEmpty {
                        Text("Enter your command here...\ne.g., sudo systemctl restart nginx")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.quaternary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $snippetBody)
                        .font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(minHeight: 120)
                }

                // 底部提示栏：变量语法说明 + 字符计数
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("Use {{variable}} syntax for dynamic values. Multi-line commands supported.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text("\(snippetBody.count) chars")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.quaternary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
            }
        }
    }

    // MARK: - 终端预览卡

    /// 终端风格的命令预览卡片
    ///
    /// 模拟终端界面，包含：
    /// - 窗口控制按钮（红/黄/绿圆点）
    /// - 行号栏
    /// - 命令文本（带基础语法高亮：注释灰色、sudo 红色、变量蓝色）
    /// - 剪贴板复制按钮
    private var previewCard: some View {
        DetailCard(title: "Terminal Preview", icon: "play.display", color: .green) {
            VStack(spacing: 0) {
                // 仿终端窗口标题栏
                HStack(spacing: 6) {
                    // 窗口控制按钮（红/黄/绿）
                    Circle().fill(Color.red.opacity(0.8)).frame(width: 8, height: 8)
                    Circle().fill(Color.orange.opacity(0.8)).frame(width: 8, height: 8)
                    Circle().fill(Color.green.opacity(0.8)).frame(width: 8, height: 8)

                    Spacer()

                    Text("preview")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.3))

                    Spacer()

                    // 复制到剪贴板按钮
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippetBody, forType: .string)
                        copiedPreview = true
                        // 1.5 秒后恢复按钮状态
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedPreview = false
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copiedPreview ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9))
                            Text(copiedPreview ? "Copied" : "Copy")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(copiedPreview ? .green : Color.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(red: 0.12, green: 0.12, blue: 0.14))

                // 终端内容区域（行号 + 分隔线 + 命令文本）
                HStack(alignment: .top, spacing: 0) {
                    // 行号栏
                    let lines = snippetBody.components(separatedBy: .newlines)
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, _ in
                            Text("\(index + 1)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.2))
                                .frame(height: 20)
                        }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .padding(.vertical, 10)

                    // 垂直分隔线
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 1)
                        .padding(.vertical, 6)

                    // 命令文本（带 $ 提示符和语法高亮）
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            HStack(spacing: 0) {
                                // 首行显示 $ 提示符，续行显示 >
                                if index == 0 {
                                    Text("$ ")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.green.opacity(0.7))
                                } else if !line.isEmpty {
                                    Text("> ")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(Color.white.opacity(0.3))
                                }
                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(highlightedColor(for: line))
                            }
                            .frame(height: 20, alignment: .leading)
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.vertical, 10)

                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.08, green: 0.08, blue: 0.1))
            }
        }
    }

    // MARK: - 组织管理卡

    /// 组织管理卡片：文件夹归类和标签管理
    private var organizationCard: some View {
        DetailCard(title: "Organization", icon: "folder.badge.gearshape", color: .blue) {
            VStack(spacing: 0) {
                // 文件夹输入行
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    Text("Folder")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)

                    TextField("e.g., Docker, System, Deploy", text: $folder)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().padding(.leading, 44)

                // 标签输入行（逗号分隔）
                HStack(spacing: 10) {
                    Image(systemName: "tag")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)

                    Text("Tags")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)

                    TextField("Comma separated: nginx, restart, server", text: $tagsInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                // 解析后的标签预览胶囊
                if !parsedTags.isEmpty {
                    Divider()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(parsedTags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.purple)
                                        .frame(width: 4, height: 4)
                                    Text(tag)
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(.purple)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(Color.purple.opacity(0.1))
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    // MARK: - 元信息卡

    /// 元信息卡片：显示创建时间、更新时间和最后使用时间
    ///
    /// - Parameter snippet: 代码片段对象
    /// - Returns: 元信息卡片视图
    private func metaInfoCard(_ snippet: Snippet) -> some View {
        DetailCard(title: "Info", icon: "clock", color: .secondary) {
            VStack(spacing: 0) {
                DetailRow(
                    label: "Created",
                    value: snippet.createdAt.formatted(.dateTime.year().month().day().hour().minute()),
                    icon: "calendar"
                )
                Divider().padding(.leading, 44)
                DetailRow(
                    label: "Updated",
                    value: snippet.updatedAt.formatted(.dateTime.year().month().day().hour().minute()),
                    icon: "pencil.circle"
                )
                // 最后使用时间（可选）
                if let lastUsed = snippet.lastUsedAt {
                    Divider().padding(.leading, 44)
                    DetailRow(
                        label: "Last Used",
                        value: lastUsed.formatted(.dateTime.year().month().day().hour().minute()),
                        icon: "paperplane"
                    )
                }
            }
        }
    }

    // MARK: - 变量菜单

    /// 变量插入下拉菜单
    ///
    /// 分为"连接变量"和"日期时间"两个分组，
    /// 点击后将变量模板字符串追加到命令内容末尾。
    private var variableMenu: some View {
        Menu {
            Section("Connection Variables") {
                Button("{{host}} - Host alias") { insertVariable("{{host}}") }
                Button("{{hostname}} - Hostname") { insertVariable("{{hostname}}") }
                Button("{{user}} - Username") { insertVariable("{{user}}") }
                Button("{{port}} - Port") { insertVariable("{{port}}") }
            }
            Section("Date & Time") {
                Button("{{date}} - Current date") { insertVariable("{{date}}") }
                Button("{{time}} - Current time") { insertVariable("{{time}}") }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces")
                    .font(.system(size: 10))
                Text("More")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.purple)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.purple.opacity(0.1))
            )
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: - 底部操作栏

    /// 底部操作栏：发送到终端、复制、删除、保存
    private var bottomBar: some View {
        HStack(spacing: 10) {
            // 发送到终端按钮
            Button {
                sendToTerminal()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11))
                    Text("Send to Terminal")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        LinearGradient(
                            colors: [Color.purple, Color.purple.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.purple.opacity(0.2), radius: 4, y: 2)
            )

            // 复制片段按钮
            Button {
                duplicateSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 11))
                    Text("Duplicate")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            Spacer()

            // 删除按钮
            Button {
                showDeleteAlert = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.red.opacity(0.8))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.red.opacity(0.08))
            )
            .help("Delete Snippet")

            // 保存按钮（Cmd+S 快捷键）
            Button {
                saveSnippet()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: hasChanges ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text("Save")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(canSave ? Color.green : Color.gray.opacity(0.3))
            )
            .keyboardShortcut("s", modifiers: [.command])
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - 辅助属性与方法

    /// 是否满足保存条件：标题和命令内容均非空
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !snippetBody.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 将逗号分隔的标签输入解析为字符串数组
    private var parsedTags: [String] {
        tagsInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 变量选项数据结构，包含变量模板和描述
    private struct VariableOption {
        /// 变量模板字符串（如 "{{host}}"）
        let variable: String
        /// 变量说明文本
        let description: String
    }

    /// 常用变量列表（显示在工具栏快捷按钮中）
    private var variableOptions: [VariableOption] {
        [
            VariableOption(variable: "{{host}}", description: "Host alias"),
            VariableOption(variable: "{{hostname}}", description: "Hostname"),
            VariableOption(variable: "{{user}}", description: "Username"),
            VariableOption(variable: "{{port}}", description: "Port number"),
        ]
    }

    /// 基础语法高亮：根据行内容返回对应的预览颜色
    ///
    /// 规则：
    /// - `#` 开头 → 灰色（注释）
    /// - `sudo` 开头 → 浅红色（高权限命令）
    /// - 包含 `{{` → 浅蓝色（变量）
    /// - 其他 → 浅绿色（默认）
    ///
    /// - Parameter line: 命令文本的单行内容
    /// - Returns: 对应的显示颜色
    private func highlightedColor(for line: String) -> Color {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") {
            return Color.white.opacity(0.3) // 注释
        }
        if trimmed.hasPrefix("sudo") {
            return Color(red: 1.0, green: 0.55, blue: 0.55) // sudo 命令用浅红色
        }
        if trimmed.contains("{{") {
            return Color(red: 0.6, green: 0.8, blue: 1.0) // 变量用浅蓝色
        }
        return Color(red: 0.75, green: 0.95, blue: 0.65) // 默认绿色
    }

    // MARK: - 操作方法

    /// 从数据库加载代码片段并填充表单字段
    ///
    /// 加载完成后重置 `hasChanges` 标记
    private func loadSnippet() {
        guard let loaded = try? SnippetRepository.shared.get(id: snippetId) else { return }
        snippet = loaded
        title = loaded.title
        snippetBody = loaded.body
        folder = loaded.folder ?? ""
        tagsInput = loaded.tags.joined(separator: ", ")
        hasChanges = false
    }

    /// 将变量模板字符串追加到命令内容末尾
    ///
    /// - Parameter variable: 变量模板字符串（如 "{{host}}"）
    private func insertVariable(_ variable: String) {
        snippetBody += variable
    }

    /// 保存代码片段到数据库
    ///
    /// 流程：
    /// 1. 去除输入字段的首尾空白
    /// 2. 更新 snippet 对象的各字段
    /// 3. 写入数据库
    /// 4. 发送 `.snippetsDidChange` 通知刷新列表
    /// 5. 显示保存成功 toast（1.5 秒后自动消失）
    private func saveSnippet() {
        guard var updated = snippet else { return }
        updated.title = title.trimmingCharacters(in: .whitespaces)
        updated.body = snippetBody.trimmingCharacters(in: .whitespaces)
        updated.folder = folder.trimmingCharacters(in: .whitespaces).isEmpty ? nil : folder.trimmingCharacters(in: .whitespaces)
        updated.tags = parsedTags
        updated.updatedAt = Date()

        do {
            try SnippetRepository.shared.save(updated)
            snippet = updated
            hasChanges = false
            // 通知列表视图刷新数据
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            onSaved?()

            // 显示保存成功 toast
            withAnimation(.easeOut(duration: 0.2)) { showSavedToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.easeOut(duration: 0.3)) { showSavedToast = false }
            }
        } catch {
            errorMessage = String(localized: "Failed to save: \(error.localizedDescription)")
        }
    }

    /// 执行删除操作
    ///
    /// 从数据库删除当前片段，发送通知并调用 onDelete 回调
    private func performDelete() {
        guard let snippet = snippet else { return }
        do {
            try SnippetRepository.shared.delete(snippet)
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
        }
    }

    /// 复制当前片段（创建副本）
    ///
    /// 流程：
    /// 1. 拷贝当前片段数据，生成新 UUID
    /// 2. 标题追加 "(Copy)" 后缀
    /// 3. 重置时间戳和使用记录
    /// 4. 保存到数据库并切换选中状态到新副本
    private func duplicateSnippet() {
        guard let snippet = snippet else { return }
        var copy = snippet
        copy.id = UUID()
        copy.title = "\(snippet.title) (Copy)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.lastUsedAt = nil

        do {
            try SnippetRepository.shared.save(copy)
            NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
            // 选中新创建的副本
            AppState.shared.selectedSnippetId = copy.id
        } catch {
            errorMessage = String(localized: "Failed to duplicate: \(error.localizedDescription)")
        }
    }

    /// 将代码片段发送到当前活跃终端
    ///
    /// 流程：
    /// 1. 获取当前活跃的 SSH 会话（无会话时提示错误）
    /// 2. 若有未保存更改且可保存，先自动保存
    /// 3. 更新片段的最后使用时间
    /// 4. 使用 `snippet.render(with:)` 渲染变量占位符为实际值
    /// 5. 通过 `session.write()` 发送到终端
    private func sendToTerminal() {
        guard let snippet = snippet else { return }
        let appState = AppState.shared
        guard let session = appState.currentSession else {
            errorMessage = String(localized: "No active terminal session")
            return
        }
        // 有未保存更改时先自动保存
        if hasChanges && canSave {
            saveSnippet()
        }
        try? SnippetRepository.shared.updateLastUsed(snippet)
        // 渲染变量并发送到终端
        let rendered = snippet.render(with: session.host)
        session.write(rendered)
    }
}

// MARK: - 空选择占位视图

/// 未选中任何代码片段时的占位视图
///
/// 显示终端图标和提示文字，引导用户从列表中选择或创建新片段。
struct SnippetEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 20) {
            // 紫色渐变圆形图标
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.1), Color.purple.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                Circle()
                    .stroke(Color.purple.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                Image(systemName: "apple.terminal")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.purple.opacity(0.5), Color.purple.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("Select a snippet to edit")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Choose a snippet from the list or create a new one")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
