//
//  RecordingDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// 录制详情视图
//
// 本文件实现终端会话录制的详情展示页面，包含以下功能：
// - 录制元数据头部（标题、主机名、时长、创建时间）
// - 录制日志内容展示（由 RecordingLogView 负责渲染）
// - 底部操作栏（导出 .cast 文件、删除录制）
//
// 同时定义了 RecordingEmptyDetailView 作为未选择录制时的空状态视图。
//
// 依赖关系：
// - SessionRecording：录制数据模型
// - SessionRecordingRepository：录制数据访问层
// - RecordingLogView：录制日志内容渲染视图（定义在 RecordingPlayerView.swift）
// - Notification.Name.recordingsDidChange：录制列表变更通知
// ============================================================

import SwiftUI
import UniformTypeIdentifiers

/// 录制详情视图
///
/// 展示单个终端会话录制的详细信息，包括元数据头部、日志内容和操作按钮。
/// 通过 `recordingId` 加载对应的录制数据，支持导出和删除操作。
///
/// 线程要求：在主线程（@MainActor）上使用。
struct RecordingDetailView: View {
    /// 要展示的录制记录 ID
    let recordingId: UUID

    /// 删除完成后的回调闭包（通知父视图刷新）
    var onDelete: (() -> Void)?

    /// 从数据库加载的录制数据模型
    @State private var recording: SessionRecording?

    /// 是否显示删除确认对话框
    @State private var showDeleteAlert = false

    /// 操作错误信息（非 nil 时显示错误弹窗）
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let recording = recording {
                // 已加载录制数据，显示详情内容
                detailContent(recording)
            } else {
                // 加载中，显示进度指示器
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadRecording() }
        .onChange(of: recordingId) { _, _ in
            // 录制 ID 变化时重新加载数据
            loadRecording()
        }
        // 删除确认对话框
        .alert("Delete Recording", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete this recording? The file will also be removed.")
        }
        // 错误提示对话框
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - 详情内容

    /// 详情内容视图
    ///
    /// 垂直布局：紧凑头部 -> 分隔线 -> 日志内容 -> 分隔线 -> 底部操作栏
    ///
    /// - Parameter recording: 录制数据模型
    /// - Returns: 详情内容视图
    private func detailContent(_ recording: SessionRecording) -> some View {
        VStack(spacing: 0) {
            // 紧凑型元数据头部
            compactHeader(recording)
            Divider()

            // 录制日志内容（解析 .cast 文件并以日志形式渲染）
            RecordingLogView(filePath: recording.filePath)
                .id(recordingId)

            Divider()
            // 底部操作栏（导出、删除）
            bottomBar(recording)
        }
    }

    // MARK: - 紧凑头部

    /// 紧凑型录制元数据头部
    ///
    /// 单行显示录制图标、标题、主机名、时长和创建时间。
    ///
    /// - Parameter recording: 录制数据模型
    /// - Returns: 头部视图
    private func compactHeader(_ recording: SessionRecording) -> some View {
        HStack(spacing: 10) {
            // 波形图标
            Image(systemName: "waveform")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                // 录制标题
                Text(recording.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                // 元数据行：主机名 · 时长 · 创建时间
                HStack(spacing: 6) {
                    Text(recording.hostname)
                    Text("·")
                    Text(recording.formattedDuration)
                    Text("·")
                    Text(recording.createdAt.formatted(.dateTime.month().day().hour().minute()))
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - 底部操作栏

    /// 底部操作栏
    ///
    /// 包含导出按钮（左侧）和删除按钮（右侧）。
    ///
    /// - Parameter recording: 录制数据模型
    /// - Returns: 底部操作栏视图
    private func bottomBar(_ recording: SessionRecording) -> some View {
        HStack(spacing: 10) {
            // 导出按钮：将录制文件导出为 .cast 格式
            Button {
                exportRecording(recording)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11))
                    Text("Export")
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
            .help("Delete Recording")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        )
    }

    // MARK: - 操作方法

    /// 从数据库加载录制数据
    ///
    /// 通过 `SessionRecordingRepository` 根据 ID 获取录制记录。
    private func loadRecording() {
        recording = try? SessionRecordingRepository.shared.get(id: recordingId)
    }

    /// 执行删除操作
    ///
    /// 从数据库中删除录制记录（同时删除关联的 .cast 文件），
    /// 发送变更通知并调用 onDelete 回调。
    /// 删除失败时设置 errorMessage 弹出错误提示。
    private func performDelete() {
        guard let recording = recording else { return }
        do {
            try SessionRecordingRepository.shared.delete(recording)
            // 发送录制列表变更通知
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
        }
    }

    /// 导出录制文件
    ///
    /// 弹出 NSSavePanel 让用户选择导出位置，将 .cast 录制文件
    /// 复制到用户指定的路径。文件名默认格式为 "主机别名_日期.cast"。
    ///
    /// - Parameter recording: 要导出的录制数据模型
    private func exportRecording(_ recording: SessionRecording) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(recording.hostAlias)_\(recording.createdAt.formatted(.dateTime.year().month().day())).cast"
        panel.allowedContentTypes = [.data]

        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? FileManager.default.copyItem(
                    atPath: recording.filePath,
                    toPath: url.path
                )
            }
        }
    }
}

// MARK: - 空详情视图

/// 录制空详情视图
///
/// 当用户未选择任何录制记录时显示的占位视图，
/// 包含一个带渐变效果的波形图标和引导提示文字。
struct RecordingEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                // 渐变填充圆形背景
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.1), Color.orange.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                // 描边圆形
                Circle()
                    .stroke(Color.orange.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                // 波形图标
                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.5), Color.orange.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("Select a recording to view")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Choose a recording from the list to view details or play")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
