//
//  SnippetEditorView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// =============================================================================
// 代码片段编辑器模块 - 以 sheet 弹窗形式新建/编辑代码片段
//
// 本文件包含以下组件：
// 1. SnippetEditorView - 代码片段编辑器主视图（标题、命令、文件夹、标签、预览）
//
// 与 SnippetDetailView 的区别：
//   - SnippetDetailView 是内联式详情编辑面板（嵌入在右侧面板中）
//   - SnippetEditorView 是 sheet 弹窗式编辑器（独立窗口，适用于快速新建/编辑场景）
//
// 数据流：
//   snippet (Snippet?) → 表单字段 (@State) → save() → onSave 回调
//   变量插入 → snippetBody 追加变量模板字符串
// =============================================================================

import SwiftUI

/// 代码片段编辑器视图（sheet 弹窗形式）
///
/// 以独立 sheet 弹窗的形式提供片段的新建/编辑功能。
/// `snippet` 为 nil 时进入新建模式，否则进入编辑模式。
///
/// 包含以下表单区域：
/// - 标题输入
/// - 命令编辑器（含变量插入菜单）
/// - 文件夹分类（可选）
/// - 标签输入（可选，逗号分隔）
/// - 命令预览（终端风格）
///
/// - 关联组件：`SnippetListView`（可通过 sheet 调用）
/// - 线程要求：SwiftUI 视图，所有状态变更在主线程
struct SnippetEditorView: View {
    /// 正在编辑的片段对象，为 nil 表示新建模式
    let snippet: Snippet?

    /// 保存回调：传入保存后的 Snippet 对象
    let onSave: (Snippet?) -> Void

    /// 环境变量：用于关闭当前 sheet
    @Environment(\.dismiss) private var dismiss

    // MARK: - 表单字段状态

    /// 片段标题
    @State private var title: String = ""

    /// 片段命令内容
    @State private var snippetBody: String = ""

    /// 所属文件夹（可选）
    @State private var folder: String = ""

    /// 标签输入（逗号分隔的字符串）
    @State private var tagsInput: String = ""

    /// 是否为编辑模式（由 snippet 是否为 nil 决定）
    private var isEditing: Bool { snippet != nil }

    var body: some View {
        VStack(spacing: 0) {
            // 头部区域（图标 + 标题/副标题）
            header

            Divider()

            // 表单主体（滚动区域）
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 标题输入区域
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Title")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        TextField("e.g., Restart Nginx", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // 命令编辑区域
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Command")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            Spacer()

                            // 变量插入下拉菜单
                            Menu {
                                Section("Variables") {
                                    Button("{{host}} - Host alias") {
                                        insertVariable("{{host}}")
                                    }
                                    Button("{{hostname}} - Hostname") {
                                        insertVariable("{{hostname}}")
                                    }
                                    Button("{{user}} - Username") {
                                        insertVariable("{{user}}")
                                    }
                                    Button("{{port}} - Port") {
                                        insertVariable("{{port}}")
                                    }
                                    Button("{{date}} - Current date") {
                                        insertVariable("{{date}}")
                                    }
                                    Button("{{time}} - Current time") {
                                        insertVariable("{{time}}")
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "curlybraces")
                                    Text("Insert Variable")
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(.purple)
                            }
                            .menuStyle(.borderlessButton)
                        }

                        // 命令文本编辑器（等宽字体）
                        TextEditor(text: $snippetBody)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .frame(minHeight: 120)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )

                        // 变量语法提示
                        Text("Enter the command to execute. Supports variables like {{hostname}}, {{user}}, etc.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }

                    // 文件夹输入区域（可选）
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Folder (Optional)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        TextField("e.g., Docker, System, Deploy", text: $folder)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // 标签输入区域（可选，逗号分隔）
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tags (Optional)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        TextField("Comma separated: nginx, restart, server", text: $tagsInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                    }

                    // 命令预览区域（命令非空时显示终端风格预览）
                    if !snippetBody.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Preview")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            Text(snippetBody)
                                .font(.system(size: 12, design: .monospaced))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(red: 0.1, green: 0.1, blue: 0.12))
                                )
                                .foregroundStyle(.green)
                        }
                    }
                }
                .padding(24)
            }

            Divider()

            // 底部操作按钮（取消 / 保存）
            HStack {
                // 取消按钮（Esc 快捷键）
                Button {
                    dismiss()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 13, weight: .medium))
                        .frame(minWidth: 80)
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                Spacer()

                // 保存/创建按钮（Enter 快捷键，验证通过才可点击）
                Button {
                    save()
                } label: {
                    Text(isEditing ? "Save Changes" : "Create Snippet")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(minWidth: 100)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(canSave ? Color.purple : Color.gray.opacity(0.3))
                )
                .foregroundStyle(canSave ? Color.white : Color.secondary)
            }
            .padding(16)
        }
        .frame(width: 500, height: 580)
        // 视图出现时加载已有数据（编辑模式）
        .onAppear {
            if let snippet = snippet {
                title = snippet.title
                snippetBody = snippet.body
                folder = snippet.folder ?? ""
                tagsInput = snippet.tags.joined(separator: ", ")
            }
        }
    }

    // MARK: - 子视图

    /// 头部区域：圆形图标 + 标题/副标题
    private var header: some View {
        HStack(spacing: 12) {
            // 紫色圆形背景 + 模式图标
            ZStack {
                Circle()
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: isEditing ? "pencil" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.purple)
            }

            VStack(alignment: .leading, spacing: 2) {
                // 根据模式显示不同标题
                Text(isEditing ? "Edit Snippet" : "New Snippet")
                    .font(.system(size: 16, weight: .semibold))

                // 副标题说明
                Text(isEditing ? "Modify command snippet" : "Create a reusable command")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    // MARK: - 计算属性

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

    // MARK: - 操作方法

    /// 将变量模板字符串追加到命令内容末尾
    ///
    /// - Parameter variable: 变量模板字符串（如 "{{host}}"）
    private func insertVariable(_ variable: String) {
        snippetBody += variable
    }

    /// 保存代码片段
    ///
    /// 流程：
    /// 1. 去除各字段的首尾空白
    /// 2. 编辑模式：更新已有片段的标题、命令、文件夹、标签和更新时间
    /// 3. 新建模式：创建新的 Snippet 对象
    /// 4. 通过 onSave 回调返回片段对象，关闭 sheet
    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedBody = snippetBody.trimmingCharacters(in: .whitespaces)
        let trimmedFolder = folder.trimmingCharacters(in: .whitespaces)

        var newSnippet: Snippet
        if let existing = snippet {
            // 编辑模式：基于已有片段更新字段
            newSnippet = existing
            newSnippet.title = trimmedTitle
            newSnippet.body = trimmedBody
            newSnippet.folder = trimmedFolder.isEmpty ? nil : trimmedFolder
            newSnippet.tags = parsedTags
            newSnippet.updatedAt = Date()
        } else {
            // 新建模式：创建全新的片段
            newSnippet = Snippet(
                title: trimmedTitle,
                body: trimmedBody,
                tags: parsedTags,
                folder: trimmedFolder.isEmpty ? nil : trimmedFolder
            )
        }

        onSave(newSnippet)
        dismiss()
    }
}

#Preview {
    SnippetEditorView(snippet: nil) { _ in }
}
