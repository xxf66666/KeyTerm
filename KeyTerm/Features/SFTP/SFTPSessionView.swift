//
//  SFTPSessionView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// SFTP 会话主视图
//
// 本文件实现 SFTP 会话的完整视图容器，根据连接状态展示不同的 UI：
// - 就绪/执行中/传输中：显示文件浏览器 + 传输队列 + 状态栏
// - 连接中：显示加载动画
// - 失败：显示错误信息和重试按钮
// - 空状态：无活跃会话时显示引导提示
//
// 依赖关系：
// - AppState：全局应用状态，获取当前 SFTP 会话
// - SFTPController：SFTP 连接控制器，管理连接状态和文件操作
// - SFTPBrowserView：双面板文件浏览器子视图
// - SFTPTransferQueueView：文件传输队列子视图
// ============================================================

import SwiftUI

/// SFTP 会话主视图（浏览器 + 传输队列 + 状态栏）
///
/// 作为 SFTP 功能的顶层容器视图，根据当前选中会话的连接状态
/// 动态切换显示内容。包含连接状态栏、文件浏览器和传输队列三个主要区域。
///
/// 线程要求：在主线程（@MainActor）上使用。
struct SFTPSessionView: View {
    /// 全局应用状态，用于获取当前选中的 SFTP 会话
    @State private var appState = AppState.shared

    var body: some View {
        Group {
            if let controller = appState.currentSFTPSession {
                // 存在活跃会话时显示会话内容
                sessionContent(controller)
            } else {
                // 无活跃会话时显示空状态引导
                sftpEmptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 会话内容视图
    ///
    /// 根据 SFTP 控制器的连接状态分别渲染不同的界面：
    /// - `.ready` / `.executing` / `.transferring`：状态栏 + 文件浏览器 + 传输队列
    /// - `.failed`：错误状态视图（含重试按钮）
    /// - 其他（connecting 等）：连接中加载视图
    ///
    /// - Parameter controller: 当前 SFTP 会话的控制器实例
    /// - Returns: 对应状态的视图
    private func sessionContent(_ controller: SFTPController) -> some View {
        VStack(spacing: 0) {
            // 顶部连接状态栏（始终显示）
            sftpStatusBar(controller)

            if case .ready = controller.state {
                // 就绪状态：显示文件浏览器 + 传输队列
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // 底部传输队列面板
                transferQueueView(controller)
            } else if case .executing = controller.state {
                // 命令执行中：仍然显示浏览器（允许继续浏览）
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                transferQueueView(controller)
            } else if case .transferring = controller.state {
                // 文件传输中：仍然显示浏览器
                SFTPBrowserView(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                transferQueueView(controller)
            } else if case .failed(let error) = controller.state {
                // 连接失败：显示错误信息和重试按钮
                sftpErrorState(error, controller: controller)
            } else {
                // 其他状态（connecting / waitingForPassword 等）：显示加载动画
                sftpConnectingState(controller)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 状态栏

    /// SFTP 连接状态栏
    ///
    /// 显示在会话视图顶部，包含：
    /// - 左侧：连接状态指示灯（颜色随状态变化）+ 状态文本
    /// - 右侧：SFTP 标签（就绪时显示）+ 断开连接按钮
    ///
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 状态栏视图
    private func sftpStatusBar(_ controller: SFTPController) -> some View {
        HStack(spacing: 12) {
            // 连接状态指示灯（发光效果）
            ZStack {
                // 外层光晕
                Circle()
                    .fill(sftpStatusColor(controller).opacity(0.2))
                    .frame(width: 16, height: 16)
                    .blur(radius: 4)

                // 内层实心圆点
                Circle()
                    .fill(sftpStatusColor(controller))
                    .frame(width: 8, height: 8)
            }

            // 状态文本（等宽字体）
            Text(sftpStatusText(controller))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer()

            // 就绪状态时显示 "SFTP" 标签胶囊
            if case .ready = controller.state {
                Text("SFTP")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.teal.opacity(0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.teal.opacity(0.1))
                    )
            }

            // 断开连接按钮
            Button {
                controller.disconnect()
                // 断开后从会话列表中移除
                if let index = appState.selectedSFTPSessionIndex {
                    appState.removeSFTPSession(at: index)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 10))
                    Text("Disconnect")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.red.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.5))
        )
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .bottom
        )
    }

    /// 根据 SFTP 连接状态返回对应的指示灯颜色
    ///
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 状态对应的颜色
    private func sftpStatusColor(_ controller: SFTPController) -> Color {
        switch controller.state {
        case .ready, .executing, .transferring:
            // 就绪/执行中/传输中：绿色
            return Color(red: 0.2, green: 0.9, blue: 0.6)
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            // 连接中/等待认证：黄色
            return Color(red: 1.0, green: 0.8, blue: 0.0)
        case .disconnected:
            // 已断开：灰色
            return Color.secondary.opacity(0.5)
        case .failed:
            // 失败：红色
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        }
    }

    /// 根据 SFTP 连接状态返回对应的状态文本
    ///
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 状态描述文本
    private func sftpStatusText(_ controller: SFTPController) -> String {
        switch controller.state {
        case .ready: return "● \(controller.host.hostname)"
        case .executing: return String(localized: "⟳ Executing command...")
        case .transferring: return String(localized: "↕ Transferring...")
        case .connecting: return String(localized: "⟳ Connecting...")
        case .waitingForPassword: return String(localized: "🔐 Password required")
        case .waitingForPassphrase: return String(localized: "🔑 Passphrase required")
        case .waitingForHostKeyConfirm: return String(localized: "⚠️  Host key verification")
        case .disconnected: return String(localized: "○ Disconnected")
        case .failed(let error): return "✗ \(error)"
        }
    }

    // MARK: - 操作方法

    /// 创建传输队列视图
    ///
    /// 将控制器的活跃传输列表传递给 `SFTPTransferQueueView`，并绑定重试回调。
    ///
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 传输队列视图
    private func transferQueueView(_ controller: SFTPController) -> some View {
        SFTPTransferQueueView(
            transfers: controller.activeTransfers,
            onRetry: { transfer in
                retryTransfer(transfer, controller: controller)
            }
        )
    }

    /// 重试失败的传输任务
    ///
    /// 根据传输方向（上传/下载）重新发起传输请求。
    ///
    /// - Parameter transfer: 需要重试的传输任务
    /// - Parameter controller: SFTP 控制器实例
    private func retryTransfer(_ transfer: SFTPTransfer, controller: SFTPController) {
        if transfer.direction == .upload {
            controller.upload(localPath: transfer.localPath, remotePath: transfer.remotePath)
        } else {
            controller.download(remotePath: transfer.remotePath, localPath: transfer.localPath)
        }
    }

    // MARK: - 状态视图

    /// 无活跃 SFTP 会话时的空状态视图
    ///
    /// 显示一个带渐变圆环的图标和引导提示文字，
    /// 提示用户从侧边栏或标签栏创建新的 SFTP 会话。
    private var sftpEmptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                // 渐变填充圆形背景
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.1), Color.teal.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)

                // 描边圆形
                Circle()
                    .stroke(Color.teal.opacity(0.15), lineWidth: 1.5)
                    .frame(width: 100, height: 100)

                // 传输图标
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.5), Color.teal.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No SFTP Sessions")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Create a new SFTP session from the sidebar or use the SFTP button in the tab bar")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }

    /// SFTP 连接中状态视图
    ///
    /// 显示加载动画和正在连接的主机名，用于连接建立过程中。
    ///
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 连接中状态视图
    private func sftpConnectingState(_ controller: SFTPController) -> some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
            Text("Connecting to \(controller.host.hostname)...")
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// SFTP 连接失败状态视图
    ///
    /// 显示警告图标、错误信息和重试按钮。
    /// 用户点击重试后会重新发起连接。
    ///
    /// - Parameter error: 错误描述字符串
    /// - Parameter controller: SFTP 控制器实例
    /// - Returns: 错误状态视图
    private func sftpErrorState(_ error: String, controller: SFTPController) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.red.opacity(0.6))

            Text(error)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            // 重试连接按钮
            Button {
                controller.connect()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    Text("Retry")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal)
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
