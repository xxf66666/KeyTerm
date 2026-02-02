//
//  SFTPListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// SFTP 会话列表侧边栏视图
//
// 本文件实现 SFTP 模块的侧边栏列表视图，分为两个区域：
// - 活跃会话区：展示当前已建立的 SFTP 连接会话，可切换选中
// - 可连接主机区：展示数据库中所有已配置的主机（排除已有活跃会话的），
//   点击即可创建新的 SFTP 连接
//
// 依赖关系：
// - AppState：全局应用状态，管理 SFTP 会话集合和选中索引
// - Host / HostRepository：主机数据模型和数据访问层
// - HostIconView：主机图标渲染组件
// - Notification.Name.hostsDidChange：主机列表变更通知
// ============================================================

import SwiftUI

/// SFTP 侧边栏列表视图
///
/// 显示活跃的 SFTP 会话和所有可连接的主机列表。
/// 用户可以点击活跃会话进行切换，也可以点击主机快速创建新的 SFTP 连接。
///
/// 线程要求：在主线程（@MainActor）上使用，因为直接操作 AppState。
struct SFTPListView: View {
    /// 全局应用状态，管理 SFTP 会话列表和选中索引
    @State private var appState = AppState.shared

    /// 从数据库加载的所有主机列表
    @State private var hosts: [Host] = []

    /// 搜索关键词，用于过滤主机列表
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏和搜索框
            header

            Divider()

            // 活跃会话区（仅在有活跃会话时显示）
            if !appState.sftpSessions.isEmpty {
                sessionsSection
            }

            // 可连接主机列表区
            hostListSection

            Spacer(minLength: 0)
        }
        .onAppear { loadHosts() }
        // 监听主机列表变更通知，及时刷新
        .onReceive(NotificationCenter.default.publisher(for: .hostsDidChange)) { _ in
            loadHosts()
        }
    }

    // MARK: - 过滤后的主机列表

    /// 经过搜索关键词过滤和排除已有活跃会话的主机列表
    ///
    /// 过滤逻辑：
    /// 1. 如果有搜索关键词，按别名、主机名、用户名进行模糊匹配
    /// 2. 排除已有活跃 SFTP 会话的主机（避免重复连接）
    private var filteredHosts: [Host] {
        let list: [Host]
        if searchText.isEmpty {
            list = hosts
        } else {
            let keyword = searchText.lowercased()
            list = hosts.filter {
                $0.alias.lowercased().contains(keyword) ||
                $0.hostname.lowercased().contains(keyword) ||
                ($0.user?.lowercased().contains(keyword) ?? false)
            }
        }
        // 排除已有活跃 SFTP 会话的主机
        let activeHostIds = Set(appState.sftpSessions.map(\.host.id))
        return list.filter { !activeHostIds.contains($0.id) }
    }

    // MARK: - 子视图

    /// 顶部标题栏
    ///
    /// 包含 SFTP 图标标题和搜索输入框，搜索框支持实时过滤。
    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // SFTP 图标（渐变色）
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 20))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.teal, Color.teal.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("SFTP")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()
            }

            // 搜索框：按主机名/别名/用户名搜索
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                TextField("Search hosts...", text: $searchText)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    /// 活跃 SFTP 会话列表区
    ///
    /// 以列表形式展示当前所有活跃的 SFTP 会话，每个会话显示：
    /// - 连接状态指示点（绿色=就绪，橙色=其他状态）
    /// - 主机图标和名称
    /// - 连接字符串（user@host:port）
    /// 点击可切换当前选中的 SFTP 会话。
    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 区域标题
            Text("ACTIVE SESSIONS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)

            // 遍历活跃会话列表
            ForEach(Array(appState.sftpSessions.enumerated()), id: \.element.id) { index, session in
                HStack(spacing: 10) {
                    // 连接状态指示点
                    Circle()
                        .fill(session.state == .ready ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)

                    // 主机图标
                    HostIconView(iconName: session.host.iconName, size: 16)
                        .foregroundStyle(.teal)

                    // 主机名称和连接字符串
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.host.displayName)
                            .font(.system(size: 13, weight: .medium))
                        Text(session.host.connectionString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // 右箭头指示
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                // 选中高亮背景
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(appState.selectedSFTPSessionIndex == index ? Color.teal.opacity(0.1) : Color.clear)
                        .padding(.horizontal, 8)
                )
                .onTapGesture {
                    // 切换当前选中的 SFTP 会话
                    appState.selectedSFTPSessionIndex = index
                }
            }

            Divider()
                .padding(.top, 6)
        }
    }

    /// 可连接主机列表区
    ///
    /// 展示所有尚未建立 SFTP 连接的主机。用户点击即可快速创建新的 SFTP 会话。
    /// 如果没有配置主机或搜索无结果，显示相应的空状态提示。
    private var hostListSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 区域标题
            Text("HOSTS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)

            if filteredHosts.isEmpty {
                // 空状态提示
                VStack(spacing: 8) {
                    if hosts.isEmpty {
                        // 完全没有主机配置
                        Text("No hosts configured")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text("Add hosts from the sidebar first")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    } else {
                        // 搜索无匹配结果
                        Text("No matching hosts")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                // 可滚动的主机列表
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredHosts) { host in
                            hostRow(host)

                            // 条目之间的分隔线（最后一个不加）
                            if host.id != filteredHosts.last?.id {
                                Divider().padding(.leading, 52)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    /// 单个主机行视图
    ///
    /// 显示主机图标、名称、连接字符串和连接箭头图标。
    /// 点击后立即为该主机创建新的 SFTP 会话。
    ///
    /// - Parameter host: 要显示的主机数据模型
    /// - Returns: 主机行视图
    private func hostRow(_ host: Host) -> some View {
        HStack(spacing: 10) {
            // 主机图标（带背景圆角矩形）
            HostIconView(iconName: host.iconName, size: 18)
                .foregroundStyle(.teal.opacity(0.8))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal.opacity(0.08))
                )

            // 主机名称和连接字符串
            VStack(alignment: .leading, spacing: 2) {
                Text(host.displayName)
                    .font(.system(size: 13, weight: .medium))

                Text(host.connectionString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // 连接箭头图标
            Image(systemName: "arrow.right.circle")
                .font(.system(size: 14))
                .foregroundStyle(.teal.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            // 点击创建新的 SFTP 会话
            _ = appState.createSFTPSession(for: host)
        }
    }

    // MARK: - 数据加载

    /// 从数据库加载所有主机列表
    ///
    /// 通过 `HostRepository` 获取全部主机数据。
    /// 加载失败时使用空数组作为降级处理。
    private func loadHosts() {
        hosts = (try? HostRepository.shared.getAll()) ?? []
    }
}

// MARK: - 通知名称扩展

extension Notification.Name {
    /// 主机列表变更通知
    ///
    /// 当主机数据发生增删改时发送此通知，供需要刷新主机列表的视图监听。
    static let hostsDidChange = Notification.Name("hostsDidChange")
}
