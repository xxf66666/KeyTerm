//
//  IdentityListView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// ============================================================================
// 身份列表视图模块
//
// 本文件实现 SSH 身份（Identity）的列表管理界面，包含：
// - 身份列表的展示与选择
// - 通过文件选择器导入私钥文件
// - 身份的右键上下文菜单（重新验证、删除）
// - 空列表占位引导视图
//
// 同时定义了辅助视图：
// - IdentityRowView：身份列表行视图（图标、名称、路径、验证状态）
//
// 依赖关系：
// - AppState：全局状态，管理当前选中的身份 ID
// - IdentityRepository：身份数据的持久化读写
// - HostRepository：查询关联主机（删除前解除绑定）
// - PrivateKeyStore：私钥文件的沙盒内复制存储
// - BookmarkManager：创建和验证安全作用域书签
// ============================================================================

import SwiftUI
import UniformTypeIdentifiers

// MARK: - 身份列表视图

/// SSH 身份列表视图
///
/// 作为设置页 "Identities" 标签的主视图，以列表形式展示所有已导入的
/// SSH 身份（私钥、SSH Agent、密码类型）。支持通过文件选择器添加新密钥、
/// 右键菜单操作（重新验证、删除），以及响应外部通知刷新列表。
///
/// 选中的身份 ID 存储在 `AppState.selectedIdentityId`，
/// 供右侧详情视图 `IdentityDetailView` 使用。
///
/// 线程要求：运行在主线程（SwiftUI 视图）
struct IdentityListView: View {
    /// 全局应用状态，用于管理当前选中的身份 ID
    @State private var appState = AppState.shared
    /// 当前所有身份的列表数据
    @State private var identities: [Identity] = []
    /// 是否显示文件选择器（导入私钥）
    @State private var showingFilePicker = false
    /// 是否显示删除确认弹窗
    @State private var showingDeleteAlert = false
    /// 待删除的身份对象（用于弹窗展示信息）
    @State private var identityToDelete: Identity?
    /// 错误提示消息，非 nil 时显示错误弹窗
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏（标题 + 添加按钮）
            header

            Divider()

            // 列表区域：有数据时展示列表，无数据时展示空状态引导
            if identities.isEmpty {
                emptyState
            } else {
                List(selection: Binding(
                    get: {
                        // 获取当前选中的身份对象
                        identities.first { $0.id == appState.selectedIdentityId }
                    },
                    set: { identity in
                        // 更新全局选中状态
                        appState.selectedIdentityId = identity?.id
                    }
                )) {
                    ForEach(identities) { identity in
                        IdentityRowView(
                            identity: identity,
                            isSelected: identity.id == appState.selectedIdentityId
                        )
                        .tag(identity)
                        .contextMenu {
                            identityContextMenu(for: identity)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        // 文件选择器：导入私钥文件
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            handleFileSelection(result)
        }
        // 删除确认弹窗
        .alert("Delete Identity", isPresented: $showingDeleteAlert, presenting: identityToDelete) { identity in
            Button("Delete", role: .destructive) {
                deleteIdentity(identity)
            }
            Button("Cancel", role: .cancel) {}
        } message: { identity in
            Text("Are you sure you want to delete \"\(identity.keyDisplayName ?? "Unknown")\"?")
        }
        // 通用错误弹窗
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
        // 视图出现时加载数据
        .onAppear {
            loadIdentities()
        }
        // 监听身份数据变更通知，自动刷新列表
        .onReceive(NotificationCenter.default.publisher(for: .identitiesDidChange)) { _ in
            loadIdentities()
        }
    }

    // MARK: - 子视图

    /// 顶部标题栏视图
    ///
    /// 包含钥匙图标、"SSH Identities" 标题和 "Add Key" 按钮
    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("SSH Identities")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            // 添加密钥按钮
            Button {
                showingFilePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add Key")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan)
                    .shadow(color: Color.cyan.opacity(0.3), radius: 6, y: 2)
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    /// 空列表占位视图
    ///
    /// 当没有任何已导入的身份时显示，包含引导图标、提示文字和添加按钮
    private var emptyState: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.cyan.opacity(0.2), lineWidth: 2)
                    .frame(width: 80, height: 80)

                Image(systemName: "key.fill")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.6), Color.cyan.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 6) {
                Text("No SSH Keys")
                    .font(.system(size: 16, weight: .semibold))

                Text("Add private keys for SSH authentication")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            // 添加私钥快捷按钮
            Button {
                showingFilePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add Private Key")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan)
                    .shadow(color: Color.cyan.opacity(0.3), radius: 6, y: 2)
            )
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 构建身份列表行的右键上下文菜单
    ///
    /// 密钥文件类型额外提供 "Revalidate" 选项，所有类型均可删除。
    ///
    /// - Parameter identity: 目标身份对象
    /// - Returns: 上下文菜单内容
    @ViewBuilder
    private func identityContextMenu(for identity: Identity) -> some View {
        // 仅密钥文件类型提供重新验证选项
        if identity.type == .keyfile {
            Button {
                revalidateKeyfile(identity)
            } label: {
                Label("Revalidate", systemImage: "arrow.clockwise")
            }

            Divider()
        }

        // 删除选项
        Button(role: .destructive) {
            identityToDelete = identity
            showingDeleteAlert = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    // MARK: - 数据操作

    /// 从数据库加载所有身份记录
    ///
    /// 同时检查当前选中的身份是否仍存在，若已被删除则清除选中状态。
    private func loadIdentities() {
        do {
            identities = try IdentityRepository.shared.getAll()
            // 如果选中的身份已不存在，清除选中状态
            if let selectedId = appState.selectedIdentityId,
               !identities.contains(where: { $0.id == selectedId }) {
                appState.selectedIdentityId = nil
            }
        } catch {
            errorMessage = String(localized: "Failed to load identities: \(error.localizedDescription)")
        }
    }

    /// 处理文件选择器返回的结果，导入私钥文件
    ///
    /// 导入流程：
    /// 1. 获取用户选择的文件 URL 并开始访问安全作用域资源
    /// 2. 通过 PrivateKeyStore 将密钥文件复制到应用沙盒内
    /// 3. 为复制后的文件创建安全作用域书签
    /// 4. 创建 Identity 记录并保存到数据库
    /// 5. 刷新列表并自动选中新添加的身份
    ///
    /// - Parameter result: 文件选择器返回的 URL 数组或错误
    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }

            // 开始访问安全作用域资源（沙盒环境必须）
            guard url.startAccessingSecurityScopedResource() else {
                errorMessage = String(localized: "Failed to access the selected file")
                return
            }

            defer { url.stopAccessingSecurityScopedResource() }

            do {
                let identityId = UUID()
                // 将私钥文件复制到应用容器内
                let importedURL = try PrivateKeyStore.shared.importKey(
                    from: url,
                    identityId: identityId,
                    displayName: url.lastPathComponent
                )
                // 为容器内文件创建安全作用域书签
                let bookmark = try BookmarkManager.shared.createBookmark(for: importedURL)

                // 构造身份对象
                let identity = Identity(
                    id: identityId,
                    type: .keyfile,
                    keyPathBookmark: bookmark,
                    keyDisplayName: url.lastPathComponent,
                    keychainRef: nil
                )

                // 持久化保存
                try IdentityRepository.shared.save(identity)

                // 刷新列表并选中新身份
                loadIdentities()
                appState.selectedIdentityId = identityId

            } catch {
                errorMessage = String(localized: "Failed to add identity: \(error.localizedDescription)")
            }

        case .failure(let error):
            // 忽略用户主动取消的情况
            if (error as NSError).code != NSUserCancelledError {
                errorMessage = String(localized: "Failed to select file: \(error.localizedDescription)")
            }
        }
    }

    /// 删除指定身份
    ///
    /// 流程：
    /// 1. 查询并解除所有关联主机的身份绑定
    /// 2. 若删除的是当前选中身份，清除选中状态
    /// 3. 从数据库删除身份记录
    /// 4. 刷新列表
    ///
    /// - Parameter identity: 要删除的身份对象
    private func deleteIdentity(_ identity: Identity) {
        do {
            // 解除所有关联主机的身份引用
            let linkedHosts = try HostRepository.shared.getByIdentity(identityId: identity.id)
            for var host in linkedHosts {
                host.identityId = nil
                try HostRepository.shared.save(host)
            }

            // 如果删除的是当前选中身份，清除选中
            if appState.selectedIdentityId == identity.id {
                appState.selectedIdentityId = nil
            }

            // 删除身份记录
            try IdentityRepository.shared.delete(identity)

            // 刷新列表
            loadIdentities()

        } catch {
            errorMessage = String(localized: "Failed to delete identity: \(error.localizedDescription)")
        }
    }

    /// 重新验证密钥文件的可访问性
    ///
    /// 通过 IdentityRepository 验证密钥文件是否仍然可以通过书签访问，
    /// 并以弹窗形式告知用户验证结果。
    ///
    /// - Parameter identity: 要验证的身份对象
    private func revalidateKeyfile(_ identity: Identity) {
        let isValid = IdentityRepository.shared.validateKeyfile(for: identity)

        if isValid {
            errorMessage = String(localized: "Identity is valid and accessible")
        } else {
            errorMessage = String(localized: "Identity file is not accessible. Please select it again.")
        }
    }
}

// MARK: - 身份列表行视图

/// 身份列表中的单行视图
///
/// 展示身份的图标、名称、类型标签、文件路径（密钥文件类型）以及验证状态徽标。
/// 支持鼠标悬停高亮效果，选中状态通过右侧箭头颜色区分。
///
/// 线程要求：运行在主线程（SwiftUI 视图）
struct IdentityRowView: View {
    /// 要展示的身份对象
    let identity: Identity
    /// 是否为当前选中状态
    var isSelected: Bool = false
    /// 鼠标是否悬停在行上
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            // 类型图标（圆形背景）
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(iconColor)
            }

            // 名称和附加信息
            VStack(alignment: .leading, spacing: 4) {
                // 显示名称
                Text(identity.keyDisplayName ?? "Unknown")
                    .font(.system(size: 13, weight: .medium))

                // 类型标签 + 文件路径
                HStack(spacing: 6) {
                    Text(typeLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    // 密钥文件类型额外展示路径
                    if let path = displayPath {
                        Text("•")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)

                        Text(path)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            // 密钥文件类型显示验证状态徽标
            if identity.type == .keyfile {
                validationBadge
            }

            // 右侧箭头指示器（选中时青色，未选中时灰色）
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.cyan : Color.gray.opacity(0.4))
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color(nsColor: .controlBackgroundColor).opacity(0.5) : Color.clear)
        )
        // 鼠标悬停动画
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    // MARK: - 计算属性

    /// 根据身份类型返回对应的 SF Symbols 图标名
    private var iconName: String {
        switch identity.type {
        case .keyfile: return "key.fill"
        case .agent: return "network"
        case .password: return "lock.fill"
        }
    }

    /// 根据身份类型返回对应的主题颜色
    private var iconColor: Color {
        switch identity.type {
        case .keyfile: return .cyan
        case .agent: return .green
        case .password: return .orange
        }
    }

    /// 根据身份类型返回本地化的类型标签文本
    private var typeLabel: String {
        switch identity.type {
        case .keyfile: return String(localized: "Private Key")
        case .agent: return String(localized: "SSH Agent")
        case .password: return String(localized: "Password")
        }
    }

    /// 获取密钥文件的显示路径
    ///
    /// 仅密钥文件类型有效，通过 BookmarkManager 从书签数据解析文件路径。
    /// 非密钥文件类型返回 nil。
    private var displayPath: String? {
        guard identity.type == .keyfile,
              let bookmark = identity.keyPathBookmark else {
            return nil
        }

        return BookmarkManager.shared.filePath(from: bookmark)
    }

    /// 验证状态徽标视图
    ///
    /// 通过 BookmarkManager 验证书签是否有效：
    /// - 有效：绿色对勾图标
    /// - 无效：橙色警告三角图标
    private var validationBadge: some View {
        Group {
            if let bookmark = identity.keyPathBookmark,
               BookmarkManager.shared.validateBookmark(bookmark) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.green)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - 通知名称扩展

/// 身份数据变更通知名称
///
/// 当身份数据发生增删改操作时发送此通知，
/// `IdentityListView` 监听并自动刷新列表。
extension Notification.Name {
    static let identitiesDidChange = Notification.Name("identitiesDidChange")
}

#Preview {
    IdentityListView()
        .frame(width: 600, height: 400)
}
