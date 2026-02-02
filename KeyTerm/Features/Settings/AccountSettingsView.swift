//
//  AccountSettingsView.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// 账户设置视图模块
//
// 本文件实现 iCloud 账户管理和数据同步设置界面，包含：
// - 未登录状态：Apple ID 登录引导（Sign in with Apple）
// - 已登录状态：
//   - 账户信息展示与登出
//   - 同步状态监控（状态、最后同步时间、待处理变更数）
//   - 手动同步 / 从云端下载操作
//   - iCloud Keychain 凭证同步开关
//   - 数据管理（清除本地数据 / 清除云端数据）
//
// 依赖关系：
// - AuthState：Apple ID 认证状态管理（登录、登出、用户信息）
// - SyncEngine：iCloud 数据同步引擎（同步状态、操作、清理）
// - KeychainManager：钥匙串凭证同步管理（迁移到同步/本地模式）
// ============================================================================

import AuthenticationServices
import SwiftUI

// MARK: - 账户设置视图

/// 账户设置视图
///
/// 作为设置页 "Account" 标签的主视图，根据用户的登录状态
/// 展示不同内容：
/// - 未登录：显示 iCloud 同步引导和 Sign in with Apple 按钮
/// - 已登录：显示账户信息、同步状态、凭证同步设置和数据管理功能
///
/// 线程要求：运行在主线程（SwiftUI 视图），异步操作通过 Task 执行
struct AccountSettingsView: View {
    /// Apple ID 认证状态管理器
    @State private var authState = AuthState.shared
    /// iCloud 数据同步引擎
    @State private var syncEngine = SyncEngine.shared
    /// 是否显示登出确认弹窗
    @State private var showSignOutConfirm = false
    /// 是否显示清除本地数据确认弹窗
    @State private var showClearLocalConfirm = false
    /// 是否显示清除云端数据确认弹窗
    @State private var showClearCloudConfirm = false
    /// 是否正在执行清除操作
    @State private var isClearing = false

    var body: some View {
        // 根据登录状态切换视图
        if authState.isLoggedIn {
            loggedInView
        } else {
            loggedOutView
        }
    }

    // MARK: - 未登录视图

    /// 未登录状态视图
    ///
    /// 居中展示 iCloud 图标、说明文字和 Sign in with Apple 登录按钮。
    /// 登录过程中显示进度指示器，登录失败时显示错误信息。
    private var loggedOutView: some View {
        VStack(spacing: 16) {
            Spacer()

            // iCloud 图标
            Image(systemName: "icloud")
                .font(.system(size: 44))
                .foregroundStyle(.blue.opacity(0.7))

            // 标题
            Text("iCloud Sync")
                .font(.title3)
                .fontWeight(.semibold)

            // 说明文字
            Text("Sign in to sync hosts, keys, and snippets across Macs via iCloud.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            // Sign in with Apple 按钮
            SignInWithAppleButton(.signIn, onRequest: { request in
                request.requestedScopes = [.fullName, .email]
            }, onCompletion: { result in
                Task {
                    await authState.handleSignInResult(result)
                }
            })
            .signInWithAppleButtonStyle(.whiteOutline)
            .frame(width: 220, height: 40)
            .padding(.top, 4)

            // 登录进行中指示器
            if authState.isSigningIn {
                ProgressView()
                    .controlSize(.small)
            }

            // 登录错误信息
            if let error = authState.signInError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: 320)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 已登录视图

    /// 已登录状态视图
    ///
    /// 以滚动列表形式展示四个设置分区：
    /// 1. Account —— 用户信息和登出按钮
    /// 2. Sync Status —— 同步状态、最后同步时间、待处理变更、操作按钮
    /// 3. Credential Sync —— iCloud Keychain 凭证同步开关
    /// 4. Data Management —— 清除本地数据 / 清除云端数据
    private var loggedInView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // ---- 账户信息分区 ----
                Section {
                    HStack(spacing: 12) {
                        // 用户头像图标
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.blue)

                        // 用户名称和邮箱
                        VStack(alignment: .leading, spacing: 2) {
                            if let name = authState.currentUser?.displayName {
                                Text(name)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            if let email = authState.currentUser?.email {
                                Text(email)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        // 登出按钮
                        Button(role: .destructive) {
                            showSignOutConfirm = true
                        } label: {
                            Text("Sign Out")
                                .font(.system(size: 12))
                        }
                        .controlSize(.small)
                    }
                } header: {
                    Text("Account")
                        .font(.headline)
                }

                Divider()

                // ---- 同步状态分区 ----
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        // 同步状态行（图标 + 文本 + 进度指示器）
                        HStack(spacing: 8) {
                            syncStatusIcon
                            Text(syncStatusText)
                                .font(.system(size: 13))
                            Spacer()
                            // 同步进行中时显示旋转指示器
                            if syncEngine.status == .syncing {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }

                        // 最后同步时间
                        HStack {
                            Text("Last Sync")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(lastSyncText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        // 待处理变更数
                        HStack {
                            Text("Pending Changes")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(syncEngine.pendingChangeCount)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        // 同步错误信息（如有）
                        if let error = syncEngine.lastError {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                Text(error)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }

                        // 同步操作按钮
                        HStack(spacing: 8) {
                            // 立即同步
                            Button {
                                Task { await syncEngine.fullSync() }
                            } label: {
                                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(syncEngine.status == .syncing)

                            // 从云端下载全部数据
                            Button {
                                Task { try? await syncEngine.pullAllFromCloud() }
                            } label: {
                                Label("Download from Cloud", systemImage: "icloud.and.arrow.down")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(syncEngine.status == .syncing)
                        }
                    }
                } header: {
                    Text("Sync Status")
                        .font(.headline)
                }

                Divider()

                // ---- 凭证同步分区 ----
                Section {
                    Toggle(isOn: Binding(
                        get: { KeychainManager.shared.isSyncEnabled },
                        set: { newValue in
                            // 根据开关状态迁移凭证的同步属性
                            if newValue {
                                // 启用同步：将本地凭证迁移为 iCloud 同步模式
                                KeychainManager.shared.migrateToSynchronizable()
                            } else {
                                // 禁用同步：将同步凭证迁移为仅本地模式
                                KeychainManager.shared.migrateToLocal()
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iCloud Keychain Sync")
                                .font(.system(size: 13))
                            Text("Sync SSH passwords and passphrases via iCloud Keychain (end-to-end encrypted)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Credential Sync")
                        .font(.headline)
                }

                Divider()

                // ---- 数据管理分区 ----
                Section {
                    VStack(spacing: 12) {
                        // 清除本地数据
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Clear Local Data")
                                    .font(.system(size: 13))
                                Text("Delete all local hosts, groups, tags, and snippets")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                showClearLocalConfirm = true
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(isClearing)
                        }

                        Divider()

                        // 清除云端数据
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Clear Cloud Data")
                                    .font(.system(size: 13))
                                Text("Delete all synced data from iCloud, local data is not affected")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                showClearCloudConfirm = true
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(isClearing)
                        }

                        // 清除操作进行中指示器
                        if isClearing {
                            HStack {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Processing...")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Data Management")
                        .font(.headline)
                }
            }
            .padding(24)
        }
        // 清除本地数据确认弹窗
        .alert("Confirm Clear Local Data", isPresented: $showClearLocalConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task {
                    isClearing = true
                    defer { isClearing = false }
                    try? await syncEngine.clearLocalData()
                }
            }
        } message: {
            Text("This will delete all local hosts, groups, tags, and snippets. This action cannot be undone. Cloud data is not affected.")
        }
        // 清除云端数据确认弹窗
        .alert("Confirm Clear Cloud Data", isPresented: $showClearCloudConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task {
                    isClearing = true
                    defer { isClearing = false }
                    try? await syncEngine.clearCloudData()
                }
            }
        } message: {
            Text("This will delete all synced data from iCloud. This action cannot be undone. Local data is not affected.")
        }
        // 登出确认弹窗
        .alert("Confirm Sign Out", isPresented: $showSignOutConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Sign Out", role: .destructive) {
                Task {
                    await authState.signOut()
                }
            }
        } message: {
            Text("Your data will remain on this device but will no longer sync.")
        }
    }

    // MARK: - 辅助视图与计算属性

    /// 同步状态图标视图
    ///
    /// 根据 SyncEngine 的当前状态显示不同颜色和图标：
    /// - idle（空闲）：绿色对勾
    /// - syncing（同步中）：蓝色循环箭头
    /// - error（错误）：橙色感叹号
    /// - disabled（已禁用）：灰色叉号
    private var syncStatusIcon: some View {
        Group {
            switch syncEngine.status {
            case .idle:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .syncing:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.blue)
            case .error:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            case .disabled:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 14))
    }

    /// 同步状态文本
    ///
    /// 返回与当前同步状态对应的本地化描述文字
    private var syncStatusText: LocalizedStringKey {
        switch syncEngine.status {
        case .idle: return "Sync Ready"
        case .syncing: return "Syncing..."
        case .error: return "Sync Error"
        case .disabled: return "Sync Disabled"
        }
    }

    /// 最后同步时间的相对描述文本
    ///
    /// 使用 `RelativeDateTimeFormatter` 将最后同步时间格式化为相对描述
    /// （如 "2 min ago"），如果从未同步则返回 "Never"。
    private var lastSyncText: String {
        guard let date = syncEngine.lastSyncDate else {
            return String(localized: "Never")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
