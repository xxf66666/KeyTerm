//
//  ImportSSHConfigView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// ============================================================================
// SSH 配置导入视图模块
//
// 本文件实现从 SSH 配置文件（~/.ssh/config）导入主机信息的交互界面，包含：
// - 导入源选择（默认路径 ~/.ssh/config 或自定义文件）
// - 导入进度展示
// - 导入结果汇总（成功数、跳过数、错误数）
// - 错误详情列表展示
//
// 同时定义了辅助视图：
// - StatView：统计数值展示组件
//
// 导入流程：
// 1. 用户选择导入源（默认路径或自定义文件）
// 2. 调用 SSHConfigImporter 解析并导入配置
// 3. 展示导入结果（成功 / 跳过 / 错误统计）
//
// 依赖关系：
// - SSHConfigImporter：解析 SSH 配置文件并导入到数据库
// - ImportResult：导入结果数据模型
// ============================================================================

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - SSH 配置导入视图

/// SSH 配置文件导入视图
///
/// 作为模态弹窗展示，引导用户从 `~/.ssh/config` 或自定义文件
/// 导入 SSH 主机配置。视图经历三个状态：
/// 1. 选项视图 —— 选择导入源
/// 2. 导入中视图 —— 显示进度指示器
/// 3. 结果视图 —— 显示导入统计和错误详情
///
/// 线程要求：运行在主线程（SwiftUI 视图），导入操作通过 Task 在后台执行
struct ImportSSHConfigView: View {
    /// 环境变量：用于关闭当前模态窗口
    @Environment(\.dismiss) private var dismiss
    /// 是否正在执行导入操作
    @State private var importing = false
    /// 导入完成后的结果对象
    @State private var result: ImportResult?
    /// 错误提示消息，非 nil 时显示错误弹窗
    @State private var errorMessage: String?
    /// 是否显示自定义文件选择器
    @State private var showingFilePicker = false

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏
            header

            Divider()

            // 主内容区域：根据当前状态切换显示
            if importing {
                // 正在导入：显示进度
                importingView
            } else if let result {
                // 导入完成：显示结果
                resultView(result)
            } else {
                // 初始状态：显示导入选项
                optionsView
            }

            Divider()

            // 底部操作栏（取消 / 完成按钮）
            footer
        }
        // 根据是否有结果动态调整窗口高度
        .frame(width: 500, height: result != nil ? 450 : 350)
        // 自定义文件选择器
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { fileResult in
            handleFileSelection(fileResult)
        }
        // 错误弹窗
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
    }

    // MARK: - 子视图

    /// 顶部标题栏视图
    ///
    /// 包含导入图标、"Import SSH Config" 标题和关闭按钮
    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Import SSH Config")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            // 关闭按钮
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    /// 导入选项视图
    ///
    /// 提供两个导入源选择：
    /// 1. 默认路径（~/.ssh/config）—— 直接触发导入
    /// 2. 选择文件 —— 打开文件选择器后触发导入
    private var optionsView: some View {
        VStack(spacing: 24) {
            // 说明文字
            VStack(spacing: 8) {
                Text("Import hosts from SSH config file")
                    .font(.system(size: 14))

                Text("Choose where to import from:")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            // 导入选项卡片
            VStack(spacing: 12) {
                // 选项一：默认路径
                Button {
                    importDefault()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Default Location")
                                .font(.system(size: 14, weight: .medium))

                            Text("~/.ssh/config")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                // 选项二：自定义文件
                Button {
                    showingFilePicker = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Choose File...")
                                .font(.system(size: 14, weight: .medium))

                            Text("Select a custom SSH config file")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
        }
        .padding(24)
    }

    /// 导入进行中视图
    ///
    /// 显示居中的进度指示器和提示文字
    private var importingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)

            Text("Importing hosts...")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 导入结果视图
    ///
    /// 展示导入完成后的统计信息：
    /// - 顶部状态图标（成功绿色 / 有错误橙色）
    /// - 三列统计数值（已导入 / 已跳过 / 错误）
    /// - 错误详情列表（仅在有错误时显示）
    ///
    /// - Parameter result: 导入结果对象
    /// - Returns: 结果视图
    private func resultView(_ result: ImportResult) -> some View {
        VStack(spacing: 20) {
            // 结果摘要
            VStack(spacing: 12) {
                // 状态图标（有错误时显示警告图标，否则显示成功图标）
                Image(systemName: result.hasErrors ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(result.hasErrors ? .orange : .green)

                Text("Import Complete")
                    .font(.system(size: 18, weight: .semibold))

                // 三列统计数值
                HStack(spacing: 24) {
                    StatView(label: "Imported", value: result.imported, color: .green)
                    StatView(label: "Skipped", value: result.skipped, color: .orange)
                    StatView(label: "Errors", value: result.errors.count, color: .red)
                }
            }

            // 错误详情列表（仅在有错误时展示）
            if result.hasErrors {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Errors")
                        .font(.system(size: 13, weight: .semibold))

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(result.errors, id: \.0) { host, error in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.red)

                                    VStack(alignment: .leading, spacing: 2) {
                                        // 出错的主机名
                                        Text(host)
                                            .font(.system(size: 12, weight: .medium, design: .monospaced))

                                        // 错误描述
                                        Text(error)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .frame(maxHeight: 150)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                }
            }
        }
        .padding(24)
    }

    /// 底部操作栏视图
    ///
    /// 根据当前状态显示不同按钮：
    /// - 有导入结果时：显示 "Done" 按钮（默认快捷键 Return）
    /// - 初始状态时：显示 "Cancel" 按钮（快捷键 Escape）
    private var footer: some View {
        HStack {
            Spacer()

            if result != nil {
                // 导入完成后的 "Done" 按钮
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(minWidth: 70)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan)
                )
                .foregroundStyle(.white)
            } else {
                // 初始状态的 "Cancel" 按钮
                Button {
                    dismiss()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 13, weight: .medium))
                        .frame(minWidth: 70)
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    // MARK: - 导入操作

    /// 从默认路径（~/.ssh/config）导入 SSH 配置
    ///
    /// 在后台 Task 中调用 `SSHConfigImporter.importDefaultConfig`，
    /// 完成后切换到主线程更新 UI 状态。不覆盖已存在的同名主机。
    private func importDefault() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
        panel.nameFieldStringValue = "config"
        panel.prompt = String(localized: "Import")

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            importConfig(from: url, requiresSecurityScope: true)
        }
    }

    /// 处理文件选择器返回的结果，从自定义文件导入 SSH 配置
    ///
    /// - Parameter fileResult: 文件选择器返回的 URL 数组或错误
    private func handleFileSelection(_ fileResult: Result<[URL], Error>) {
        switch fileResult {
        case .success(let urls):
            guard let url = urls.first else { return }

            Task {
                importConfig(from: url, requiresSecurityScope: true)
            }

        case .failure(let error):
            // 忽略用户主动取消的情况
            if (error as NSError).code != NSUserCancelledError {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func importConfig(from url: URL, requiresSecurityScope: Bool) {
        Task {
            importing = true

            var didStartAccess = false
            if requiresSecurityScope {
                didStartAccess = url.startAccessingSecurityScopedResource()
                if !didStartAccess {
                    await MainActor.run {
                        errorMessage = String(localized: "Failed to access the selected file")
                        importing = false
                    }
                    return
                }
            }

            defer {
                if didStartAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let importResult = try await SSHConfigImporter.importConfig(from: url, overwriteExisting: false)
                await MainActor.run {
                    result = importResult
                    importing = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    importing = false
                }
            }
        }
    }
}

// MARK: - 统计数值组件

/// 统计数值展示视图
///
/// 用于在导入结果页面展示单个统计项（如 "Imported: 5"），
/// 以大号数字 + 底部标签的方式呈现。
struct StatView: View {
    /// 统计项标签文本（如 "Imported"、"Skipped"）
    let label: String
    /// 统计数值
    let value: Int
    /// 数值颜色
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            // 大号数字
            Text("\(value)")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(color)

            // 标签文字
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ImportSSHConfigView()
}
