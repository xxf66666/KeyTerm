//
//  IdentityDetailView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// 身份详情视图模块
//
// 本文件实现 SSH 身份（Identity）的详情展示页面，包含：
// - 身份基本信息展示（名称、类型、图标）
// - SSH 密钥信息卡片（密钥类型、格式、加密状态、文件大小、指纹）
// - 私钥 / 公钥内容预览与复制
// - 密钥文件路径展示
// - 密钥有效性状态检查
// - 关联主机列表展示
// - 重新验证 / 删除操作
//
// 同时定义了两个通用辅助视图：
// - DetailCard：带标题栏的卡片容器
// - DetailRow：键值对展示行
// - IdentityEmptyDetailView：未选中身份时的占位视图
//
// 依赖关系：
// - IdentityRepository：身份数据的持久化读写
// - HostRepository：查询关联主机
// - BookmarkManager：安全作用域书签的解析与验证
// - SSHKeyParser：密钥文件的解析、内容读取、指纹计算、公钥派生
// ============================================================================

import SwiftUI

// MARK: - 身份详情视图

/// SSH 身份详情视图
///
/// 以滚动卡片布局展示某个 `Identity` 的完整信息，包括密钥元数据、
/// 私钥/公钥内容、文件路径、有效性状态以及关联的主机列表。
/// 支持内联编辑名称、重新验证密钥文件和删除操作。
///
/// 使用方式：在身份列表的右侧详情区域嵌入，传入 `identityId` 即可。
/// 当 `identityId` 变化时自动重新加载数据。
struct IdentityDetailView: View {
    /// 要展示的身份唯一标识符，由父视图传入
    let identityId: UUID
    /// 删除成功后的回调闭包，用于通知父视图刷新列表
    var onDelete: (() -> Void)?

    // MARK: - 数据状态

    /// 从数据库加载的身份对象
    @State private var identity: Identity?
    /// 解析后的 SSH 密钥元信息（类型、格式、加密状态等）
    @State private var keyInfo: SSHKeyInfo?
    /// 使用该身份的主机列表
    @State private var linkedHosts: [Host] = []
    /// 密钥文件是否可访问（通过书签验证）
    @State private var isValid: Bool = true
    /// 密钥文件的本地路径字符串
    @State private var filePath: String?

    // MARK: - 密钥内容状态

    /// 私钥文件的文本内容（用于预览）
    @State private var privateKeyContent: String?
    /// 公钥文本内容（通过 ssh-keygen 派生）
    @State private var publicKeyContent: String?
    /// 密钥指纹字符串（SHA256 格式）
    @State private var fingerprint: String?
    /// 是否正在后台派生公钥
    @State private var isLoadingPublicKey = false

    // MARK: - 编辑状态

    /// 是否处于名称编辑模式
    @State private var isEditingName = false
    /// 编辑中的名称文本
    @State private var editedName = ""
    /// 是否显示删除确认弹窗
    @State private var showDeleteAlert = false
    /// 错误提示消息，非 nil 时显示错误弹窗
    @State private var errorMessage: String?

    // MARK: - 视图主体

    var body: some View {
        Group {
            if let identity = identity {
                // 身份数据已加载，显示详情内容
                detailContent(identity)
            } else {
                // 数据加载中，显示进度指示器
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loadData() }
        // 当选中的身份 ID 变化时重新加载
        .onChange(of: identityId) { _, _ in loadData() }
        // 删除确认弹窗
        .alert("Delete Identity", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) { performDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if linkedHosts.isEmpty {
                Text("Are you sure you want to delete \"\(identity?.keyDisplayName ?? "this key")\"? This cannot be undone.")
            } else {
                Text("This key is used by \(linkedHosts.count) host(s). Deleting will remove the key association from these hosts.\n\nAre you sure?")
            }
        }
        // 通用错误弹窗
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let msg = errorMessage { Text(msg) }
        }
    }

    // MARK: - 主内容区域

    /// 构建详情页的主内容视图
    ///
    /// 以纵向滚动布局依次展示：头部信息 → 密钥信息卡片 → 私钥内容 →
    /// 公钥内容 → 文件路径 → 状态 → 关联主机 → 操作按钮。
    ///
    /// - Parameter identity: 当前展示的身份对象
    /// - Returns: 完整的详情内容视图
    @ViewBuilder
    private func detailContent(_ identity: Identity) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                // 顶部头像 + 名称 + 类型标签
                headerSection(identity)

                VStack(spacing: 20) {
                    // 密钥信息卡片（类型、格式、加密状态等）
                    if let keyInfo = keyInfo {
                        keyInfoCard(keyInfo)
                    }

                    // 私钥内容预览卡片
                    if let content = privateKeyContent {
                        keyContentCard(
                            title: "Private Key",
                            icon: "lock.rectangle",
                            color: .cyan,
                            content: content
                        )
                    }

                    // 公钥内容卡片（含加载中 / 不可用状态）
                    publicKeyCard()

                    // 文件路径信息卡片
                    fileInfoCard(identity)

                    // 有效性状态卡片
                    statusCard(identity)

                    // 关联主机列表卡片
                    if !linkedHosts.isEmpty {
                        linkedHostsCard()
                    }

                    // 底部操作按钮（重新验证 / 删除）
                    actionsSection(identity)
                }
                .padding(24)
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }

    // MARK: - 头部区域

    /// 构建头部区域：圆形图标 + 可编辑名称 + 类型标签
    ///
    /// - Parameter identity: 当前身份对象
    /// - Returns: 头部视图
    private func headerSection(_ identity: Identity) -> some View {
        VStack(spacing: 16) {
            // 根据身份类型渲染不同颜色和图标的圆形头像
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [iconColor(for: identity).opacity(0.2), iconColor(for: identity).opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)

                Circle()
                    .stroke(iconColor(for: identity).opacity(0.3), lineWidth: 1.5)
                    .frame(width: 72, height: 72)

                Image(systemName: iconName(for: identity))
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(iconColor(for: identity))
            }

            // 名称区域（支持内联编辑）
            VStack(spacing: 6) {
                if isEditingName {
                    // 编辑模式：文本框 + 确认 / 取消按钮
                    HStack(spacing: 8) {
                        TextField("Key Name", text: $editedName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 18, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                            .frame(maxWidth: 300)
                            .onSubmit { saveName() }

                        Button { saveName() } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)

                        Button { isEditingName = false } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    // 展示模式：名称文本 + 编辑铅笔按钮
                    HStack(spacing: 8) {
                        Text(identity.keyDisplayName ?? "Unknown")
                            .font(.system(size: 18, weight: .semibold))

                        Button {
                            editedName = identity.keyDisplayName ?? ""
                            isEditingName = true
                        } label: {
                            Image(systemName: "pencil.circle")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 类型标签胶囊
                Text(typeLabel(for: identity))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(iconColor(for: identity))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(iconColor(for: identity).opacity(0.12))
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

    // MARK: - 密钥信息卡片

    /// 构建密钥元信息卡片，展示类型、格式、加密状态、文件大小、指纹、修改日期
    ///
    /// - Parameter info: 从 SSHKeyParser 解析获得的密钥信息
    /// - Returns: 密钥信息卡片视图
    private func keyInfoCard(_ info: SSHKeyInfo) -> some View {
        DetailCard(title: "Key Information", icon: "key.viewfinder", color: .cyan) {
            VStack(spacing: 0) {
                DetailRow(label: "Type", value: info.keyType, icon: "tag")
                Divider().padding(.leading, 36)
                DetailRow(label: "Format", value: info.format, icon: "doc.text")
                Divider().padding(.leading, 36)
                DetailRow(label: "Encrypted", value: info.isEncrypted ? "Yes" : "No",
                         icon: info.isEncrypted ? "lock.fill" : "lock.open",
                         valueColor: info.isEncrypted ? .orange : .secondary)
                Divider().padding(.leading, 36)
                DetailRow(label: "File Size", value: SSHKeyParser.formatFileSize(info.fileSize), icon: "doc")
                // 指纹信息（如果可用）
                if let fp = fingerprint {
                    Divider().padding(.leading, 36)
                    DetailRow(label: "Fingerprint", value: fp, icon: "hand.point.up.braille")
                }
                // 修改日期（如果可用）
                if let modDate = info.modificationDate {
                    Divider().padding(.leading, 36)
                    DetailRow(label: "Modified", value: modDate.formatted(.dateTime.year().month().day().hour().minute()), icon: "clock")
                }
            }
        }
    }

    // MARK: - 密钥内容卡片（私钥 / 公钥通用）

    /// 构建密钥内容预览卡片，支持文本选择和一键复制
    ///
    /// - Parameter title: 卡片标题（如 "Private Key"、"Public Key"）
    /// - Parameter icon: SF Symbols 图标名
    /// - Parameter color: 主题色
    /// - Parameter content: 密钥文本内容
    /// - Returns: 密钥内容卡片视图
    private func keyContentCard(title: String, icon: String, color: Color, content: String) -> some View {
        DetailCard(title: title, icon: icon, color: color) {
            VStack(alignment: .leading, spacing: 0) {
                // 密钥文本预览区（等宽字体，最多 12 行）
                Text(content)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(12)
                    .truncationMode(.tail)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                // 复制到剪贴板按钮
                HStack {
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(content, forType: .string)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                            Text("Copy")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(color)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    // MARK: - 公钥卡片

    /// 构建公钥内容卡片，根据加载状态展示三种情况：
    /// 1. 正在派生公钥 → 显示加载动画
    /// 2. 公钥已获取 → 显示公钥内容卡片
    /// 3. 公钥不可用 → 显示提示信息
    @ViewBuilder
    private func publicKeyCard() -> some View {
        if isLoadingPublicKey {
            // 派生公钥中
            DetailCard(title: "Public Key", icon: "lock.open", color: .green) {
                HStack {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text("Deriving public key...")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        } else if let pubKey = publicKeyContent {
            // 公钥已就绪，复用通用内容卡片
            keyContentCard(
                title: "Public Key",
                icon: "lock.open",
                color: .green,
                content: pubKey
            )
        } else {
            // 公钥不可用（可能密钥加密或文件不可访问）
            DetailCard(title: "Public Key", icon: "lock.open", color: .secondary) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("Unavailable (key may be encrypted or inaccessible)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        }
    }

    // MARK: - 文件信息卡片

    /// 构建文件路径信息卡片，展示密钥文件的完整路径并支持复制
    ///
    /// - Parameter identity: 当前身份对象
    /// - Returns: 文件信息卡片视图
    private func fileInfoCard(_ identity: Identity) -> some View {
        DetailCard(title: "File", icon: "folder", color: .blue) {
            VStack(spacing: 0) {
                if let path = filePath {
                    // 有路径：展示路径文本 + 复制按钮
                    HStack(spacing: 10) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 20)

                        Text(path)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)

                        Spacer()

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(path, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy Path")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                } else {
                    // 路径不可用
                    HStack {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(.orange)
                        Text("Path unavailable")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - 状态卡片

    /// 构建有效性状态卡片，展示密钥文件是否可访问
    ///
    /// - Parameter identity: 当前身份对象
    /// - Returns: 状态卡片视图
    private func statusCard(_ identity: Identity) -> some View {
        DetailCard(title: "Status", icon: "checkmark.shield", color: isValid ? .green : .orange) {
            HStack(spacing: 12) {
                // 状态图标圆圈
                ZStack {
                    Circle()
                        .fill(isValid ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .frame(width: 36, height: 36)

                    Image(systemName: isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(isValid ? .green : .orange)
                }

                // 状态文字说明
                VStack(alignment: .leading, spacing: 2) {
                    Text(isValid ? "Valid" : "Inaccessible")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isValid ? .green : .orange)

                    Text(isValid ? "Key file is accessible and ready to use" : "Key file cannot be accessed. Try re-importing.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: - 关联主机卡片

    /// 构建关联主机列表卡片，展示所有使用该身份的主机
    private func linkedHostsCard() -> some View {
        DetailCard(title: "Used by Hosts (\(linkedHosts.count))", icon: "server.rack", color: .green) {
            VStack(spacing: 0) {
                ForEach(Array(linkedHosts.enumerated()), id: \.element.id) { index, host in
                    HStack(spacing: 10) {
                        // 主机图标
                        Image(systemName: host.iconName ?? "desktopcomputer")
                            .font(.system(size: 12))
                            .foregroundStyle(.green)
                            .frame(width: 20)

                        // 主机名称和连接字符串
                        VStack(alignment: .leading, spacing: 2) {
                            Text(host.displayName)
                                .font(.system(size: 13, weight: .medium))

                            Text(host.connectionString)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    // 列表项之间的分割线（最后一项不加）
                    if index < linkedHosts.count - 1 {
                        Divider().padding(.leading, 44)
                    }
                }
            }
        }
    }

    // MARK: - 操作按钮区域

    /// 构建底部操作按钮区域：重新验证（仅密钥文件类型）和删除
    ///
    /// - Parameter identity: 当前身份对象
    /// - Returns: 操作按钮视图
    private func actionsSection(_ identity: Identity) -> some View {
        HStack(spacing: 12) {
            // 仅密钥文件类型显示重新验证按钮
            if identity.type == .keyfile {
                Button {
                    revalidate()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("Revalidate")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan.opacity(0.1))
                )
            }

            Spacer()

            // 删除按钮
            Button {
                showDeleteAlert = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("Delete")
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.red.opacity(0.1))
            )
        }
        .padding(.top, 8)
    }

    // MARK: - 数据加载

    /// 从数据库加载身份信息及其关联数据
    ///
    /// 加载流程：
    /// 1. 通过 IdentityRepository 获取 Identity 对象
    /// 2. 重置所有密钥内容状态
    /// 3. 如果是密钥文件类型，解析书签获取路径、验证状态、密钥信息、私钥内容、指纹
    /// 4. 在后台线程派生公钥（调用 ssh-keygen，可能耗时）
    /// 5. 查询关联主机列表
    private func loadData() {
        guard let loaded = try? IdentityRepository.shared.get(id: identityId) else {
            return
        }
        identity = loaded

        // 重置密钥内容相关状态
        privateKeyContent = nil
        publicKeyContent = nil
        fingerprint = nil

        // 解析密钥文件路径并获取密钥详情
        if let bookmark = loaded.keyPathBookmark {
            filePath = BookmarkManager.shared.filePath(from: bookmark)
            isValid = BookmarkManager.shared.validateBookmark(bookmark)
            keyInfo = SSHKeyParser.parse(bookmark: bookmark)
            privateKeyContent = SSHKeyParser.readKeyContent(bookmark: bookmark)
            fingerprint = SSHKeyParser.fingerprint(bookmark: bookmark)

            // 在后台线程派生公钥（ssh-keygen 调用可能阻塞）
            isLoadingPublicKey = true
            DispatchQueue.global(qos: .userInitiated).async {
                let pubKey = SSHKeyParser.derivePublicKey(bookmark: bookmark)
                DispatchQueue.main.async {
                    publicKeyContent = pubKey
                    isLoadingPublicKey = false
                }
            }
        }

        // 查询使用该身份的所有主机
        linkedHosts = (try? HostRepository.shared.getByIdentity(identityId: identityId)) ?? []
    }

    /// 保存编辑后的身份名称
    ///
    /// 流程：去除首尾空格 → 非空校验 → 更新数据库 → 刷新本地状态 → 退出编辑模式
    private func saveName() {
        guard var updated = identity else { return }
        let trimmed = editedName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        updated.keyDisplayName = trimmed
        do {
            try IdentityRepository.shared.update(updated)
            identity = updated
            isEditingName = false
        } catch {
            errorMessage = String(localized: "Failed to update name: \(error.localizedDescription)")
        }
    }

    /// 重新验证密钥文件的可访问性
    ///
    /// 通过 BookmarkManager 验证书签有效性，并重新解析密钥信息、
    /// 内容、指纹和公钥。
    private func revalidate() {
        guard let identity = identity else { return }
        isValid = IdentityRepository.shared.validateKeyfile(for: identity)
        if let bookmark = identity.keyPathBookmark {
            keyInfo = SSHKeyParser.parse(bookmark: bookmark)
            privateKeyContent = SSHKeyParser.readKeyContent(bookmark: bookmark)
            fingerprint = SSHKeyParser.fingerprint(bookmark: bookmark)

            // 后台派生公钥
            isLoadingPublicKey = true
            DispatchQueue.global(qos: .userInitiated).async {
                let pubKey = SSHKeyParser.derivePublicKey(bookmark: bookmark)
                DispatchQueue.main.async {
                    publicKeyContent = pubKey
                    isLoadingPublicKey = false
                }
            }
        }
    }

    /// 执行删除操作
    ///
    /// 流程：
    /// 1. 先解除所有关联主机的身份绑定（将 host.identityId 置空）
    /// 2. 再从数据库删除身份记录
    /// 3. 通过 onDelete 回调通知父视图
    private func performDelete() {
        guard let identity = identity else { return }
        do {
            // 先解除所有关联主机的身份引用
            for var host in linkedHosts {
                host.identityId = nil
                try HostRepository.shared.save(host)
            }
            // 删除身份记录
            try IdentityRepository.shared.delete(identity)
            onDelete?()
        } catch {
            errorMessage = String(localized: "Failed to delete: \(error.localizedDescription)")
        }
    }

    // MARK: - 辅助方法

    /// 根据身份类型返回对应的 SF Symbols 图标名
    ///
    /// - Parameter identity: 身份对象
    /// - Returns: 图标名称字符串
    private func iconName(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return "key.fill"
        case .agent: return "network"
        case .password: return "lock.fill"
        }
    }

    /// 根据身份类型返回对应的主题颜色
    ///
    /// - Parameter identity: 身份对象
    /// - Returns: 对应颜色（keyfile=青色, agent=绿色, password=橙色）
    private func iconColor(for identity: Identity) -> Color {
        switch identity.type {
        case .keyfile: return .cyan
        case .agent: return .green
        case .password: return .orange
        }
    }

    /// 根据身份类型返回本地化的类型标签文本
    ///
    /// - Parameter identity: 身份对象
    /// - Returns: 本地化的类型显示文本
    private func typeLabel(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return String(localized: "Private Key")
        case .agent: return String(localized: "SSH Agent")
        case .password: return String(localized: "Password")
        }
    }
}

// MARK: - 详情卡片容器

/// 通用详情卡片容器视图
///
/// 提供统一的卡片外观：带图标和标题的头部栏 + 自定义内容区域。
/// 用于构建身份详情页中的各个信息卡片（密钥信息、文件信息、状态等）。
///
/// 使用泛型 `Content` 接受任意 SwiftUI 视图作为卡片内容。
struct DetailCard<Content: View>: View {
    /// 卡片标题文本
    let title: String
    /// 标题栏图标名（SF Symbols）
    let icon: String
    /// 主题色（用于图标着色）
    let color: Color
    /// 卡片内容构建闭包
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 卡片头部栏：图标 + 标题
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(color)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))

            Divider()

            // 自定义内容区域
            content()
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - 详情行

/// 键值对展示行视图
///
/// 用于在 `DetailCard` 内展示一行标签-值信息，
/// 可选配置左侧图标和值文本颜色。
struct DetailRow: View {
    /// 标签文本（左侧灰色说明）
    let label: String
    /// 值文本（右侧等宽字体显示）
    let value: String
    /// 可选的左侧图标名（SF Symbols），为空则不显示图标
    var icon: String = ""
    /// 值文本颜色，默认为主色
    var valueColor: Color = .primary

    var body: some View {
        HStack(spacing: 10) {
            // 可选图标
            if !icon.isEmpty {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
            }

            // 标签（固定宽度左对齐）
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

            // 值（等宽字体，支持文本选择）
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(valueColor)
                .textSelection(.enabled)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - 空选择占位视图

/// 身份未选中时的占位视图
///
/// 当用户尚未在左侧列表选中任何身份时，在右侧详情区域显示此占位视图，
/// 以渐变钥匙图标和提示文字引导用户进行选择。
struct IdentityEmptyDetailView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan.opacity(0.4), Color.cyan.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("Select a key to view details")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
    }
}
