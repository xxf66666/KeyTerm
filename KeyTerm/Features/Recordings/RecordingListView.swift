//
//  RecordingListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// 录制列表视图
//
// 本文件实现终端会话录制的列表展示页面，作为 Recordings 模块的
// 主列表视图。包含以下功能：
// - 搜索框：按标题、主机别名、主机名关键词搜索
// - 服务器筛选：按主机名过滤录制记录
// - 录制列表：以行视图形式展示每条录制记录
// - 右键菜单：播放、导出、删除操作
// - 空状态/无结果提示
//
// 依赖关系：
// - AppState：全局应用状态，管理选中的录制 ID
// - SessionRecording / SessionRecordingRepository：录制数据模型和数据访问层
// - RecordingRowView：单行录制条目视图
// - Notification.Name.recordingsDidChange：录制列表变更通知
// ============================================================

import SwiftUI
import UniformTypeIdentifiers

/// 录制列表视图
///
/// 展示所有终端会话录制记录的可搜索、可过滤列表。
/// 支持按服务器筛选、关键词搜索、右键菜单操作（播放/导出/删除）。
///
/// 线程要求：在主线程（@MainActor）上使用，因为直接操作 AppState。
struct RecordingListView: View {
    /// 全局应用状态，管理当前选中的录制 ID
    @State private var appState = AppState.shared

    /// 从数据库加载的所有录制记录
    @State private var recordings: [SessionRecording] = []

    /// 搜索关键词，用于过滤录制列表
    @State private var searchText = ""

    /// 服务器筛选条件（主机名），nil 表示不筛选
    @State private var selectedHostFilter: String? = nil

    /// 是否显示删除确认对话框
    @State private var showingDeleteAlert = false

    /// 待删除的录制记录（用于确认对话框）
    @State private var recordingToDelete: SessionRecording?

    /// 操作错误信息（非 nil 时显示错误弹窗）
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏和搜索框
            header

            Divider()

            // 筛选工具栏（服务器下拉菜单 + 清除筛选按钮）
            filterBar

            Divider()

            if recordings.isEmpty && searchText.isEmpty {
                // 没有任何录制记录时的空状态
                emptyState
            } else if filteredRecordings.isEmpty {
                // 有录制但筛选结果为空
                noResultsState
            } else {
                // 录制列表
                List(selection: Binding(
                    get: {
                        recordings.first { $0.id == appState.selectedRecordingId }
                    },
                    set: { recording in
                        appState.selectedRecordingId = recording?.id
                    }
                )) {
                    ForEach(filteredRecordings) { recording in
                        RecordingRowView(
                            recording: recording,
                            isSelected: recording.id == appState.selectedRecordingId
                        )
                        .tag(recording)
                        // 右键上下文菜单
                        .contextMenu {
                            recordingContextMenu(for: recording)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        // 删除确认对话框
        .alert("Delete Recording", isPresented: $showingDeleteAlert, presenting: recordingToDelete) { recording in
            Button("Delete", role: .destructive) {
                deleteRecording(recording)
            }
            Button("Cancel", role: .cancel) {}
        } message: { recording in
            Text("Are you sure you want to delete \"\(recording.displayTitle)\"? The recording file will also be removed.")
        }
        // 错误提示对话框
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let error = errorMessage { Text(error) }
        }
        .onAppear { loadRecordings() }
        // 监听录制列表变更通知，及时刷新
        .onReceive(NotificationCenter.default.publisher(for: .recordingsDidChange)) { _ in
            loadRecordings()
        }
    }

    // MARK: - 子视图

    /// 顶部标题栏
    ///
    /// 包含录制图标（渐变橙色）、标题、录制数量徽章和搜索输入框。
    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // 录制图标（渐变色）
                Image(systemName: "waveform")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange, Color.orange.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("Recordings")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()

                // 筛选后的录制数量胶囊标签
                if !recordings.isEmpty {
                    Text("\(filteredRecordings.count)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(Color.orange.opacity(0.8))
                        )
                }
            }

            // 搜索框：按标题/主机别名/主机名搜索
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search recordings...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))

                // 清除搜索按钮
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

    /// 筛选工具栏
    ///
    /// 包含服务器下拉筛选菜单和清除所有筛选条件的按钮。
    /// 服务器列表从录制数据中自动提取去重。
    private var filterBar: some View {
        HStack(spacing: 8) {
            // 服务器筛选下拉菜单
            Menu {
                Button {
                    selectedHostFilter = nil
                } label: {
                    HStack {
                        Text(String(localized: "All Servers"))
                        if selectedHostFilter == nil {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !uniqueHosts.isEmpty {
                    Divider()

                    // 列出所有不重复的主机名
                    ForEach(uniqueHosts, id: \.self) { host in
                        Button {
                            selectedHostFilter = host
                        } label: {
                            HStack {
                                Text(host)
                                if selectedHostFilter == host {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 10))
                    Text(selectedHostFilter ?? String(localized: "Server"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(selectedHostFilter != nil ? Color.orange.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(selectedHostFilter != nil ? Color.orange.opacity(0.5) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(selectedHostFilter != nil ? .orange : .secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // 清除所有筛选条件按钮（仅在有活跃筛选时显示）
            if hasActiveFilters {
                Button {
                    selectedHostFilter = nil
                    searchText = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                        Text(String(localized: "Clear"))
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
    }

    /// 搜索无结果时的空状态视图
    ///
    /// 显示放大镜图标和「无结果」提示，以及清除筛选按钮。
    private var noResultsState: some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)

            VStack(spacing: 6) {
                Text("No Results")
                    .font(.system(size: 16, weight: .semibold))

                Text("Try adjusting your filters")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            // 清除筛选按钮
            Button {
                selectedHostFilter = nil
                searchText = ""
            } label: {
                Text("Clear Filters")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 完全没有录制记录时的空状态视图
    ///
    /// 显示带渐变效果的波形图标和引导提示，告知用户如何创建录制。
    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.orange.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "waveform")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.6), Color.orange.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No Recordings")
                    .font(.system(size: 16, weight: .semibold))

                Text("Record terminal sessions using the REC button in the status bar")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 录制条目的右键上下文菜单
    ///
    /// 提供以下操作：
    /// - 播放：选中该录制记录
    /// - 导出：将 .cast 文件导出到用户指定位置
    /// - 删除：弹出确认对话框后删除
    ///
    /// - Parameter recording: 右键点击的录制记录
    /// - Returns: 上下文菜单视图
    @ViewBuilder
    private func recordingContextMenu(for recording: SessionRecording) -> some View {
        Button {
            appState.selectedRecordingId = recording.id
        } label: {
            Label("Play", systemImage: "play.fill")
        }

        Button {
            exportRecording(recording)
        } label: {
            Label("Export .cast File", systemImage: "square.and.arrow.up")
        }

        Divider()

        Button(role: .destructive) {
            recordingToDelete = recording
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - 计算属性

    /// 所有录制记录中不重复的主机名列表（排序后）
    ///
    /// 用于服务器筛选下拉菜单的选项。
    private var uniqueHosts: [String] {
        let hosts = Set(recordings.map { $0.hostname })
        return hosts.sorted()
    }

    /// 是否有活跃的筛选条件
    ///
    /// 当选择了服务器筛选或输入了搜索关键词时返回 true。
    private var hasActiveFilters: Bool {
        selectedHostFilter != nil || !searchText.isEmpty
    }

    /// 经过筛选和搜索后的录制列表
    ///
    /// 筛选流程：
    /// 1. 如果选择了服务器筛选，按主机名过滤
    /// 2. 如果输入了搜索关键词，按标题/主机别名/主机名模糊匹配
    private var filteredRecordings: [SessionRecording] {
        var result = recordings

        // 按服务器筛选
        if let host = selectedHostFilter {
            result = result.filter { $0.hostname == host }
        }

        // 按搜索关键词筛选
        if !searchText.isEmpty {
            let keyword = searchText.lowercased()
            result = result.filter {
                $0.title.lowercased().contains(keyword) ||
                $0.hostAlias.lowercased().contains(keyword) ||
                $0.hostname.lowercased().contains(keyword)
            }
        }

        return result
    }

    // MARK: - 操作方法

    /// 从数据库加载所有录制记录
    ///
    /// 通过 `SessionRecordingRepository` 获取全部录制数据。
    /// 如果当前选中的录制 ID 不在加载结果中，清除选中状态。
    /// 加载失败时设置 errorMessage 弹出错误提示。
    private func loadRecordings() {
        do {
            recordings = try SessionRecordingRepository.shared.getAll()
            // 检查当前选中的录制是否仍然存在
            if let selectedId = appState.selectedRecordingId,
               !recordings.contains(where: { $0.id == selectedId }) {
                appState.selectedRecordingId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load recordings: \(error.localizedDescription)")
        }
    }

    /// 删除指定的录制记录
    ///
    /// 从数据库中删除录制记录（同时删除关联的 .cast 文件），
    /// 清除选中状态、刷新列表并发送变更通知。
    ///
    /// - Parameter recording: 要删除的录制记录
    private func deleteRecording(_ recording: SessionRecording) {
        do {
            // 如果正在查看该录制，先清除选中状态
            if appState.selectedRecordingId == recording.id {
                appState.selectedRecordingId = nil
            }
            try SessionRecordingRepository.shared.delete(recording)
            loadRecordings()
            // 发送录制列表变更通知
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        } catch {
            errorMessage = String(localized: "Failed to delete recording: \(error.localizedDescription)")
        }
    }

    /// 导出录制文件
    ///
    /// 弹出 NSSavePanel 让用户选择导出位置，将 .cast 录制文件
    /// 复制到用户指定的路径。文件名默认格式为 "主机别名_日期.cast"。
    ///
    /// - Parameter recording: 要导出的录制记录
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

// MARK: - 通知名称扩展

extension Notification.Name {
    /// 录制列表变更通知
    ///
    /// 当录制数据发生增删改时发送此通知，供需要刷新录制列表的视图监听。
    static let recordingsDidChange = Notification.Name("recordingsDidChange")
}
