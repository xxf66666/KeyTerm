//
//  SFTPTransferQueueView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// SFTP 文件传输队列视图
//
// 本文件实现 SFTP 会话底部的传输队列面板，用于展示当前活跃的
// 和最近完成的文件传输任务。每个传输任务显示方向、文件名、进度、
// 状态和文件大小等信息。
//
// 主要特性：
// - 实时显示传输进度条
// - 失败任务可重试
// - 已完成任务 3 秒后自动淡出隐藏
// - 支持上传和下载两种方向
//
// 依赖关系：
// - SFTPTransfer：传输任务数据模型
// - SFTPTransferStatus：传输状态枚举
// ============================================================

import SwiftUI

/// SFTP 文件传输队列视图（底部面板）
///
/// 显示当前活跃和最近完成的文件传输任务列表。
/// 支持传输进度展示、失败重试和已完成任务自动清除。
///
/// 线程要求：在主线程（@MainActor）上使用。
struct SFTPTransferQueueView: View {
    /// 所有传输任务数组（来自 SFTPController）
    let transfers: [SFTPTransfer]

    /// 重试失败传输的回调闭包
    var onRetry: ((SFTPTransfer) -> Void)?

    /// 已隐藏（自动清除）的传输任务 ID 集合
    @State private var hiddenIds: Set<UUID> = []

    /// 过滤掉已隐藏任务后的可见传输列表
    private var visibleTransfers: [SFTPTransfer] {
        transfers.filter { !hiddenIds.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.arrow.down.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.teal)
                Text("Transfers")
                    .font(.system(size: 12, weight: .semibold))

                Spacer()

                // 可见传输数量胶囊标签
                Text("\(visibleTransfers.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(Color.teal.opacity(0.7))
                    )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            if visibleTransfers.isEmpty {
                // 无活跃传输时的占位提示
                HStack {
                    Spacer()
                    Text("No active transfers")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.vertical, 12)
            } else {
                // 可滚动的传输任务列表
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleTransfers) { transfer in
                            transferRow(transfer)
                                .transition(.opacity.combined(with: .move(edge: .trailing)))

                            // 条目之间的分隔线（最后一个不加）
                            if transfer.id != visibleTransfers.last?.id {
                                Divider().padding(.leading, 40)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 200)
        .onChange(of: transfers) { _, newTransfers in
            // 传输列表变化时检查并调度已完成任务的自动隐藏
            scheduleAutoRemove(newTransfers)
        }
    }

    // MARK: - 传输行视图

    /// 单个传输任务行视图
    ///
    /// 从左到右依次显示：方向图标、文件名+进度条/错误信息、重试按钮（失败时）、状态徽章、文件大小
    ///
    /// - Parameter transfer: 传输任务数据模型
    /// - Returns: 传输行视图
    private func transferRow(_ transfer: SFTPTransfer) -> some View {
        HStack(spacing: 10) {
            // 传输方向图标（上传蓝色，下载绿色）
            Image(systemName: transfer.directionIcon)
                .font(.system(size: 14))
                .foregroundStyle(transfer.direction == .upload ? Color.blue : Color.green)

            VStack(alignment: .leading, spacing: 3) {
                // 文件名（等宽字体，单行截断）
                Text(transfer.fileName)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)

                // 传输中显示进度条
                if transfer.status == .inProgress {
                    ProgressView(value: transfer.progress)
                        .tint(.teal)
                        .frame(maxWidth: .infinity)
                }

                // 失败时显示错误信息
                if transfer.status == .failed, let error = transfer.errorMessage {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.red.opacity(0.8))
                        .lineLimit(1)
                }
            }

            Spacer()

            // 失败时显示重试按钮
            if transfer.status == .failed {
                Button {
                    onRetry?(transfer)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("Retry")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.orange.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
            }

            // 状态徽章（圆点 + 状态文本）
            statusBadge(transfer.status)

            // 文件大小
            Text(transfer.formattedFileSize)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 状态徽章

    /// 传输状态徽章视图
    ///
    /// 显示一个圆形状态点和状态文本，封装在胶囊形背景中。
    /// 颜色根据传输状态动态变化。
    ///
    /// - Parameter status: 传输状态枚举值
    /// - Returns: 状态徽章视图
    private func statusBadge(_ status: SFTPTransferStatus) -> some View {
        HStack(spacing: 3) {
            // 状态圆点
            Circle()
                .fill(statusColor(status))
                .frame(width: 6, height: 6)

            // 状态文本
            Text(statusText(status))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(statusColor(status))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(statusColor(status).opacity(0.1))
        )
    }

    /// 根据传输状态返回对应颜色
    ///
    /// - Parameter status: 传输状态枚举值
    /// - Returns: 状态对应的颜色
    private func statusColor(_ status: SFTPTransferStatus) -> Color {
        switch status {
        case .queued: return .secondary     // 排队中：灰色
        case .inProgress: return .teal      // 传输中：蓝绿色
        case .completed: return .green      // 已完成：绿色
        case .failed: return .red           // 失败：红色
        case .cancelled: return .orange     // 已取消：橙色
        }
    }

    /// 根据传输状态返回对应的显示文本
    ///
    /// - Parameter status: 传输状态枚举值
    /// - Returns: 状态描述文本
    private func statusText(_ status: SFTPTransferStatus) -> String {
        switch status {
        case .queued: return String(localized: "Queued")
        case .inProgress: return String(localized: "Active")
        case .completed: return String(localized: "Done")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        }
    }

    // MARK: - 自动隐藏

    /// 调度已完成传输任务的自动隐藏
    ///
    /// 当传输任务状态变为 `.completed` 时，延迟 3 秒后将其 ID 加入
    /// `hiddenIds` 集合，使其从可见列表中淡出消失。
    /// 使用动画效果使过渡更加平滑。
    ///
    /// - Parameter transfers: 当前所有传输任务数组
    private func scheduleAutoRemove(_ transfers: [SFTPTransfer]) {
        for transfer in transfers where transfer.status == .completed {
            // 跳过已调度隐藏的任务
            guard !hiddenIds.contains(transfer.id) else { continue }
            let transferId = transfer.id
            // 3 秒后自动隐藏已完成的传输
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                withAnimation(.easeOut(duration: 0.3)) {
                    _ = hiddenIds.insert(transferId)
                }
            }
        }
    }
}
