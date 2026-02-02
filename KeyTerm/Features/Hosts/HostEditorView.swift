//
//  HostEditorView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// =============================================================================
// 主机编辑器模块 - 新建/编辑主机的表单视图
//
// 本文件包含以下组件：
// 1. HostEditorView   - 主机编辑器主视图（连接信息、认证、标签、高级选项）
// 2. TagToggleChip    - 标签切换胶囊按钮
// 3. FlowLayout       - 自动换行流式布局（用于标签排列）
//
// 数据流：
//   host (Host?) → 表单字段 (@State) → save() → onSave 回调 → HostRepository
//   密码单独存入 Keychain，不经过数据库
// =============================================================================

import SwiftUI

/// 主机编辑器视图（新建/编辑主机）
///
/// 以 sheet 形式弹出，提供完整的主机信息表单，包括：
/// - 基础连接信息（别名、主机名、用户名、端口）
/// - 认证方式（SSH 密钥身份 / 密码）
/// - 组织管理（标签、收藏、备注）
/// - 高级选项（ProxyJump 跳板机、额外 SSH 参数）
///
/// `host` 为 nil 时进入新建模式，否则进入编辑模式。
///
/// - 关联组件：`HostListView`（调用方）、`HostIconPicker`（图标选择弹窗）、`IdentityListView`（身份管理弹窗）
/// - 线程要求：SwiftUI 视图，所有状态变更在主线程
struct HostEditorView: View {
    /// 正在编辑的主机对象，为 nil 表示新建模式
    let host: Host?

    /// 可供选择的标签列表（由父视图传入）
    var availableTags: [HostTag] = []

    /// 保存回调：传入保存后的 Host 对象，传 nil 表示删除请求
    let onSave: (Host?) -> Void

    /// 环境变量：用于关闭当前 sheet
    @Environment(\.dismiss) private var dismiss

    // MARK: - 表单字段状态

    /// 主机别名
    @State private var alias: String = ""

    /// 主机名或 IP 地址
    @State private var hostname: String = ""

    /// SSH 登录用户名
    @State private var user: String = ""

    /// SSH 端口号（字符串形式，保存时解析为 Int）
    @State private var port: String = "22"

    /// 备注信息
    @State private var notes: String = ""

    /// 已选中的标签名称集合
    @State private var selectedTags: Set<String> = []

    /// 是否标记为收藏
    @State private var isFavorite: Bool = false

    // MARK: - 图标状态

    /// 选中的图标标识（如 "asset:server-ubuntu" 或 "sf:globe"）
    @State private var selectedIcon: String?

    /// 是否显示图标选择弹窗
    @State private var showingIconPicker = false

    // MARK: - 认证状态

    /// 选中的 SSH 身份 ID（关联 Identity 表），nil 表示使用密码认证
    @State private var selectedIdentityId: UUID?

    /// 可用的 SSH 身份列表（从 IdentityRepository 加载）
    @State private var identities: [Identity] = []

    /// 是否显示身份管理弹窗
    @State private var showingIdentityManager = false

    /// 用户输入的密码（仅在保存时写入 Keychain）
    @State private var password: String = ""

    /// 当前主机是否已在 Keychain 中保存了密码
    @State private var hasExistingPassword = false

    // MARK: - 高级选项状态

    /// 是否展开高级选项区域
    @State private var showAdvanced = false

    /// ProxyJump 跳板机地址
    @State private var proxyJump: String = ""

    /// 额外 SSH 命令行选项
    @State private var extraOptions: String = ""

    // MARK: - 表单验证状态

    /// 主机名格式错误信息（为 nil 表示验证通过）
    @State private var hostnameError: String?

    var body: some View {
        VStack(spacing: 0) {
            // 头部区域（标题图标 + 关闭按钮）
            header

            Divider()

            // 表单主体（分组 Form）
            Form {
                // 基础连接信息区段
                Section {
                    // 图标选择按钮
                    LabeledContent {
                        Button {
                            showingIconPicker = true
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                        .frame(width: 40, height: 40)

                                    HostIconView(iconName: selectedIcon, size: 22)
                                        .foregroundStyle(selectedIcon != nil ? .cyan : .secondary)
                                }
                                Text(selectedIcon != nil ? "Change" : "Select")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    } label: {
                        Text("Icon")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 别名输入
                    LabeledContent {
                        TextField("", text: $alias, prompt: Text("My Server").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Alias")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 主机名输入（必填，带实时验证）
                    LabeledContent {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("", text: $hostname, prompt: Text("example.com or 192.168.1.1").foregroundStyle(.tertiary))
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                // 验证失败时边框变红
                                                .stroke(hostnameError != nil ? Color.red.opacity(0.5) : Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                )
                                .onChange(of: hostname) { _, _ in
                                    validateHostname()
                                }

                            // 验证错误提示文本
                            if let error = hostnameError {
                                Text(error)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Hostname")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            // 必填标识
                            Text("*")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.red.opacity(0.7))
                        }
                    }

                    // 用户名输入
                    LabeledContent {
                        TextField("", text: $user, prompt: Text("root").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Username")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 端口号输入
                    LabeledContent {
                        TextField("", text: $port, prompt: Text("22").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                            .frame(width: 100)
                    } label: {
                        Text("Port")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Connection")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                // 认证方式区段
                Section {
                    // SSH 身份选择器（Picker 下拉菜单）
                    LabeledContent {
                        Picker("", selection: $selectedIdentityId) {
                            Text("None (password auth)")
                                .tag(nil as UUID?)

                            ForEach(identities) { identity in
                                HStack {
                                    Image(systemName: identityIcon(for: identity))
                                        .foregroundStyle(identityColor(for: identity))
                                    Text(identity.keyDisplayName ?? "Unknown")
                                }
                                .tag(identity.id as UUID?)
                            }
                        }
                        .pickerStyle(.menu)
                    } label: {
                        Text("Identity")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 密码输入（SecureField）
                    LabeledContent {
                        HStack(spacing: 8) {
                            SecureField("", text: $password, prompt: Text(hasExistingPassword ? "••••••••" : "Optional").foregroundStyle(.tertiary))
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(nsColor: .textBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                        )
                                )

                            // 已有密码时显示绿色勾号提示
                            if hasExistingPassword && password.isEmpty {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.green)
                                    .help("Password saved in Keychain")
                            }
                        }
                    } label: {
                        Text("Password")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 身份管理入口按钮
                    Button {
                        showingIdentityManager = true
                    } label: {
                        HStack {
                            Image(systemName: "key.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.cyan)
                            Text("Manage Identities...")
                                .font(.system(size: 12))
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("Authentication")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                } footer: {
                    // 同时配置密钥和密码时的说明
                    if selectedIdentityId != nil {
                        Text("Key and password can be configured together. SSH will try the key first.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }

                // 组织管理区段（标签、收藏、备注）
                Section {
                    // 标签选择器：使用流式布局排列可切换的标签胶囊
                    if availableTags.isEmpty {
                        LabeledContent {
                            Text("No tags available")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        } label: {
                            Text("Tags")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        LabeledContent {
                            FlowLayout(spacing: 6) {
                                ForEach(availableTags) { tag in
                                    TagToggleChip(
                                        tag: tag,
                                        isSelected: selectedTags.contains(tag.name),
                                        onToggle: {
                                            // 点击切换标签选中状态
                                            if selectedTags.contains(tag.name) {
                                                selectedTags.remove(tag.name)
                                            } else {
                                                selectedTags.insert(tag.name)
                                            }
                                        }
                                    )
                                }
                            }
                        } label: {
                            Text("Tags")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 收藏开关
                    Toggle(isOn: $isFavorite) {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.yellow)
                            Text("Favorite")
                                .font(.system(size: 13))
                        }
                    }
                    .toggleStyle(.checkbox)

                    // 备注输入
                    LabeledContent {
                        TextEditor(text: $notes)
                            .font(.system(size: 12))
                            .frame(height: 60)
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Notes")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Organization")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                // 高级选项区段（可折叠）
                DisclosureGroup(isExpanded: $showAdvanced) {
                    // ProxyJump 跳板机
                    LabeledContent {
                        TextField("", text: $proxyJump, prompt: Text("bastion.example.com").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("ProxyJump")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    // 额外 SSH 命令行选项
                    LabeledContent {
                        TextField("", text: $extraOptions, prompt: Text("-o StrictHostKeyChecking=no").foregroundStyle(.tertiary))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .textBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.cyan.opacity(0.2), lineWidth: 1)
                                    )
                            )
                    } label: {
                        Text("Extra Options")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.cyan.opacity(0.7))
                        Text("Advanced Options")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()

            // 底部操作按钮（删除 / 取消 / 保存）
            footer
        }
        .frame(width: 500, height: 600)
        // 图标选择弹窗（popover 方式）
        .popover(isPresented: $showingIconPicker) {
            HostIconPicker(selectedIcon: $selectedIcon)
        }
        // 身份管理 sheet，关闭时重新加载身份列表
        .sheet(isPresented: $showingIdentityManager) {
            IdentityListView()
                .frame(width: 600, height: 500)
                .onDisappear {
                    loadIdentities()
                }
        }
        // 视图出现时初始化表单数据
        .onAppear {
            loadHost()
            loadIdentities()
        }
    }

    // MARK: - 辅助方法

    /// 根据身份类型返回对应的 SF Symbol 图标名称
    ///
    /// - Parameter identity: SSH 身份对象
    /// - Returns: SF Symbol 名称
    private func identityIcon(for identity: Identity) -> String {
        switch identity.type {
        case .keyfile: return "key.fill"       // 密钥文件
        case .agent: return "network"          // SSH Agent
        case .password: return "lock.fill"     // 纯密码
        }
    }

    /// 根据身份类型返回对应的颜色
    ///
    /// - Parameter identity: SSH 身份对象
    /// - Returns: 标识颜色
    private func identityColor(for identity: Identity) -> Color {
        switch identity.type {
        case .keyfile: return .cyan            // 密钥文件：青色
        case .agent: return .green             // SSH Agent：绿色
        case .password: return .orange         // 纯密码：橙色
        }
    }

    /// 从 IdentityRepository 加载所有可用的 SSH 身份
    private func loadIdentities() {
        do {
            identities = try IdentityRepository.shared.getAll()
        } catch {
            print("Failed to load identities: \(error)")
        }
    }

    // MARK: - 子视图

    /// 头部区域：显示新建/编辑图标、标题文本和关闭按钮
    private var header: some View {
        HStack(spacing: 12) {
            // 根据模式显示不同图标：新建用加号、编辑用铅笔
            Image(systemName: host == nil ? "plus.circle.fill" : "pencil.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.cyan, Color.cyan.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text(host == nil ? "New Host" : "Edit Host")
                .font(.system(size: 18, weight: .semibold))

            Spacer()

            // 关闭按钮
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .symbolEffect(.bounce, value: false)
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

    /// 底部操作栏：删除按钮（仅编辑模式）、取消按钮、保存按钮
    private var footer: some View {
        HStack(spacing: 12) {
            // 删除按钮（仅在编辑已有主机时显示）
            if host != nil {
                Button {
                    onSave(nil)
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                        Text("Delete")
                            .font(.system(size: 13, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.red.opacity(0.1))
                )
            }

            Spacer()

            // 取消按钮（Esc 快捷键）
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

            // 保存按钮（Enter 快捷键，验证通过才可点击）
            Button {
                save()
            } label: {
                Text("Save")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(minWidth: 70)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!isValid)
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isValid ? Color.cyan : Color.gray.opacity(0.3))
            )
            .foregroundStyle(isValid ? .white : .secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
        )
    }

    // MARK: - 表单验证

    /// 表单整体是否有效：主机名非空且格式验证通过
    private var isValid: Bool {
        !hostname.trimmingCharacters(in: .whitespaces).isEmpty && hostnameError == nil
    }

    /// 验证主机名格式
    ///
    /// 支持两种格式：
    /// 1. 域名格式：字母数字开头结尾，中间可含字母数字、点、连字符
    /// 2. IPv4 格式：三组 `数字.` 加一组数字
    ///
    /// 空字符串视为有效（因为有独立的非空检查）
    private func validateHostname() {
        let trimmed = hostname.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            hostnameError = nil
            return
        }

        // 域名正则：以字母数字开头结尾
        let hostnamePattern = #"^[a-zA-Z0-9]([a-zA-Z0-9\-\.]*[a-zA-Z0-9])?$"#
        // IPv4 正则
        let ipPattern = #"^(\d{1,3}\.){3}\d{1,3}$"#

        if trimmed.range(of: hostnamePattern, options: .regularExpression) != nil ||
           trimmed.range(of: ipPattern, options: .regularExpression) != nil {
            hostnameError = nil
        } else {
            hostnameError = String(localized: "Invalid hostname format")
        }
    }

    // MARK: - 操作方法

    /// 将已有主机数据加载到表单字段中（编辑模式）
    ///
    /// 同时检查 Keychain 中是否已保存该主机的密码
    private func loadHost() {
        guard let host = host else { return }

        alias = host.alias
        hostname = host.hostname
        user = host.user ?? ""
        port = String(host.port)
        notes = host.notes ?? ""
        selectedTags = Set(host.tags)
        isFavorite = host.isFavorite
        proxyJump = host.proxyJump ?? ""
        extraOptions = host.extraOptions ?? ""
        selectedIdentityId = host.identityId
        selectedIcon = host.iconName

        // 检查 Keychain 中是否已有该主机的密码
        hasExistingPassword = KeychainManager.shared.getPassword(for: host) != nil
    }

    /// 保存主机信息
    ///
    /// 流程：
    /// 1. 验证表单有效性
    /// 2. 解析端口号（无效时默认 22）和标签列表
    /// 3. 构建 Host 对象（保留或生成 ID、时间戳等）
    /// 4. 若用户输入了密码，将其存入 Keychain
    /// 5. 通过 onSave 回调返回 Host 对象，关闭 sheet
    private func save() {
        guard isValid else { return }

        // 解析端口号，无效输入回退到默认 22
        let parsedPort = Int(port) ?? 22
        // 排序标签列表以保证一致性
        let parsedTags = Array(selectedTags).sorted()

        let savedHost = Host(
            id: host?.id ?? UUID(),
            alias: alias.trimmingCharacters(in: .whitespaces),
            hostname: hostname.trimmingCharacters(in: .whitespaces),
            user: user.isEmpty ? nil : user.trimmingCharacters(in: .whitespaces),
            port: parsedPort,
            groupId: host?.groupId,
            tags: parsedTags,
            notes: notes.isEmpty ? nil : notes,
            isFavorite: isFavorite,
            proxyJump: proxyJump.isEmpty ? nil : proxyJump.trimmingCharacters(in: .whitespaces),
            identityId: selectedIdentityId,
            extraOptions: extraOptions.isEmpty ? nil : extraOptions.trimmingCharacters(in: .whitespaces),
            iconName: selectedIcon,
            createdAt: host?.createdAt ?? Date(),
            updatedAt: Date(),
            lastConnectedAt: host?.lastConnectedAt,
            lastStatus: host?.lastStatus
        )

        // 密码不为空时保存到 Keychain（密码永远不存数据库）
        if !password.isEmpty {
            try? KeychainManager.shared.savePassword(password, for: savedHost)
        }

        onSave(savedHost)
        dismiss()
    }
}

// MARK: - 标签切换胶囊按钮

/// 可切换选中状态的标签胶囊按钮
///
/// 用于 `HostEditorView` 的标签选择区域，点击可切换选中/未选中状态。
/// 选中时显示标签对应颜色的背景和边框。
struct TagToggleChip: View {
    /// 标签数据（包含名称和颜色）
    let tag: HostTag

    /// 当前是否为选中状态
    let isSelected: Bool

    /// 切换回调
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 4) {
                // 标签颜色圆点
                Circle()
                    .fill(tag.colorHex.flatMap { Color(hex: $0) } ?? .gray)
                    .frame(width: 8, height: 8)
                Text(tag.name)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? (tag.colorHex.flatMap { Color(hex: $0) } ?? .gray).opacity(0.2) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? (tag.colorHex.flatMap { Color(hex: $0) } ?? .gray) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 流式布局

/// 自动换行的流式布局（Flow Layout）
///
/// 当子视图宽度总和超过容器宽度时自动换行排列。
/// 用于 `HostEditorView` 中标签胶囊的排列。
///
/// 实现了 SwiftUI `Layout` 协议，通过 `FlowResult` 内部结构
/// 计算每个子视图的位置坐标。
struct FlowLayout: Layout {
    /// 子视图之间的间距
    var spacing: CGFloat = 8

    /// 计算布局所需的整体尺寸
    ///
    /// - Parameter proposal: 父视图提供的建议尺寸
    /// - Parameter subviews: 所有子视图的代理集合
    /// - Parameter cache: 布局缓存（本实现未使用）
    /// - Returns: 布局计算后的整体尺寸
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }

    /// 放置所有子视图到计算好的位置
    ///
    /// - Parameter bounds: 布局的边界矩形
    /// - Parameter proposal: 父视图提供的建议尺寸
    /// - Parameter subviews: 所有子视图的代理集合
    /// - Parameter cache: 布局缓存（本实现未使用）
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x, y: bounds.minY + result.positions[index].y), proposal: .unspecified)
        }
    }

    /// 流式布局计算结果
    ///
    /// 在初始化时遍历所有子视图，逐个计算位置：
    /// - 当前行剩余宽度不足时换行
    /// - 记录每个子视图的位置坐标和整体尺寸
    struct FlowResult {
        /// 布局整体尺寸
        var size: CGSize = .zero

        /// 每个子视图的位置坐标
        var positions: [CGPoint] = []

        /// 初始化并执行布局计算
        ///
        /// - Parameter maxWidth: 容器最大宽度
        /// - Parameter subviews: 子视图代理集合
        /// - Parameter spacing: 子视图间距
        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0          // 当前 x 偏移
            var y: CGFloat = 0          // 当前 y 偏移
            var rowHeight: CGFloat = 0  // 当前行最大高度

            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)

                // 当前行放不下时换行
                if x + size.width > maxWidth && x > 0 {
                    x = 0
                    y += rowHeight + spacing
                    rowHeight = 0
                }

                positions.append(CGPoint(x: x, y: y))
                rowHeight = max(rowHeight, size.height)
                x += size.width + spacing
                self.size.width = max(self.size.width, x - spacing)
            }

            self.size.height = y + rowHeight
        }
    }
}

#Preview {
    HostEditorView(host: nil) { _ in }
}
