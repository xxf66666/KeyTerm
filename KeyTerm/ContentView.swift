//
//  ContentView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 主视图模块
// ----------------------------------------------------------------------------
// 本文件是 KeyTerm 应用的主界面入口，采用 NavigationSplitView 三栏布局：
//   侧边栏（Sidebar）→ 内容栏（Content）→ 详情栏（Detail/Terminal）
//
// 包含以下核心视图组件：
// 1. ContentView          — 三栏主布局，管理导航、弹窗和警告框
// 2. PasswordInputSheet   — 密码/密钥口令输入面板
// 3. SidebarView          — 侧边栏导航（主机、密钥、代码片段、录制、SFTP）
// 4. SidebarItem          — 侧边栏条目渲染辅助视图
// 5. TerminalContainerView— 终端容器（标签栏 + 终端 ZStack）
// 6. TerminalSessionView  — 单个终端会话视图（终端 + 连接进度 + 状态栏）
// 7. ConnectionProgressPanel — SSH 连接进度面板（动画+步骤列表）
// 8. ConnectionStepRow    — 连接步骤时间线条目
// 9. SessionStatusBar     — 会话底部状态栏（连接状态、录制、重连）
// 10. SessionTabBar       — 会话标签栏（多标签切换 + 代码片段 + SFTP）
// 11. SessionTab          — 单个会话标签
// 12. EmptyStateView      — 无活跃会话时的空状态引导页
//
// 线程要求：所有视图在 MainActor 上运行
// 关联组件：AppState、SSHSession、HostRepository、SnippetRepository、
//           SwiftTermView、TerminalTheme
// ============================================================================

import SwiftUI
import Combine

// MARK: - 主视图

/// 应用主视图，三栏导航布局
///
/// 使用 `NavigationSplitView` 实现 macOS 标准三栏布局：
/// - **侧边栏**：`SidebarView`（导航分区：主机、密钥、代码片段等）
/// - **内容栏**：根据侧边栏选中的分区动态切换列表视图
/// - **详情栏**：终端容器或管理详情页（密钥详情、代码片段详情等）
///
/// 同时管理以下弹窗和警告框：
/// - 主机编辑器 Sheet
/// - 密码输入 Sheet
/// - 主机密钥验证 Alert
/// - 主机密钥变更 Alert
/// - 私钥权限错误 Alert
/// - 连接验证失败 Alert
///
/// - Note: 窗口宽度低于阈值时自动折叠侧边栏为双栏模式。
///   新增会话时也自动折叠为双栏以突出终端。
struct ContentView: View {
    /// 全局应用状态单例，驱动侧边栏选择、会话管理、弹窗控制等
    @State private var appState = AppState.shared

    /// 三栏导航的列可见性状态（全部显示 / 双栏 / 单栏）
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    /// 是否显示主机编辑器 Sheet
    @State private var showHostEditor = false

    /// 计算属性：是否显示详情覆盖层（密钥/代码片段/录制/SFTP 详情页覆盖终端）
    ///
    /// 当侧边栏选中的分区为管理类（keys/snippets/recordings/sftp）时，
    /// 终端视图被隐藏，改为显示对应的详情视图。
    private var showDetailOverlay: Bool {
        switch appState.selectedSidebarSection {
        case .keys, .snippets, .recordings, .sftp:
            return true
        default:
            return false
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // ========== 侧边栏 ==========
            SidebarView()
                .navigationSplitViewColumnWidth(
                    min: Constants.UI.sidebarMinWidth,
                    ideal: Constants.UI.sidebarIdealWidth,
                    max: Constants.UI.sidebarMaxWidth
                )
        } content: {
            // ========== 内容栏：根据侧边栏选区动态切换 ==========
            switch appState.selectedSidebarSection {
            case .keys:
                // SSH 密钥列表
                IdentityListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .snippets:
                // 代码片段列表
                SnippetListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .recordings:
                // 会话录制列表
                RecordingListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .sftp:
                // SFTP 会话列表
                SFTPListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            default:
                // 默认：主机列表（按分区过滤）
                HostListView(section: appState.selectedSidebarSection)
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            }
        } detail: {
            // ========== 详情栏：终端或管理详情页 ==========
            // 使用 ZStack 叠加终端和详情页，通过 opacity 和 allowsHitTesting 控制显示
            ZStack {
                // 终端容器（始终保持在视图树中以接收 SSH 输出数据）
                TerminalContainerView(onAddHost: { showHostEditor = true })
                    .opacity(showDetailOverlay ? 0 : 1)
                    .allowsHitTesting(!showDetailOverlay)

                // SSH 密钥详情页覆盖层
                if appState.selectedSidebarSection == .keys {
                    if let identityId = appState.selectedIdentityId {
                        IdentityDetailView(
                            identityId: identityId,
                            onDelete: {
                                appState.selectedIdentityId = nil
                                NotificationCenter.default.post(name: .identitiesDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        // 未选中任何密钥时的空状态提示
                        IdentityEmptyDetailView()
                    }
                }

                // 代码片段详情页覆盖层
                if appState.selectedSidebarSection == .snippets {
                    if let snippetId = appState.selectedSnippetId {
                        SnippetDetailView(
                            snippetId: snippetId,
                            onDelete: {
                                appState.selectedSnippetId = nil
                                NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        // 未选中任何代码片段时的空状态提示
                        SnippetEmptyDetailView()
                    }
                }

                // 会话录制详情页覆盖层
                if appState.selectedSidebarSection == .recordings {
                    if let recordingId = appState.selectedRecordingId {
                        RecordingDetailView(
                            recordingId: recordingId,
                            onDelete: {
                                appState.selectedRecordingId = nil
                                NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        // 未选中任何录制时的空状态提示
                        RecordingEmptyDetailView()
                    }
                }

                // SFTP 会话视图覆盖层
                if appState.selectedSidebarSection == .sftp {
                    SFTPSessionView()
                }
            }
            // 详情页切换动画
            .animation(.easeInOut(duration: 0.2), value: appState.selectedSidebarSection)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedIdentityId)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedSnippetId)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedRecordingId)
        }
        .frame(minWidth: Constants.UI.windowMinWidth, minHeight: Constants.UI.windowMinHeight)
        // 响应窗口宽度变化，自动折叠/展开侧边栏
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            guard newWidth > 0 else { return }
            // 窗口宽度低于阈值时自动折叠为双栏
            let target: NavigationSplitViewVisibility =
                newWidth < Constants.UI.sidebarAutoCollapseWidth ? .doubleColumn : .all
            if columnVisibility != target {
                withAnimation(.easeInOut(duration: 0.25)) {
                    columnVisibility = target
                }
            }
        }
        // 新增会话时自动折叠侧边栏，突出终端区域
        .onChange(of: appState.sessions.count) { oldCount, newCount in
            if newCount > oldCount {
                withAnimation(.easeInOut(duration: 0.25)) {
                    columnVisibility = .doubleColumn
                }
            }
        }
        .navigationTitle("")
        // 工具栏：添加主机按钮
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showHostEditor = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add Host (⌘N)")
                .keyboardShortcut("n", modifiers: [.command])
            }
        }
        // ========== Sheet 弹窗 ==========
        // 主机编辑器：新建或编辑主机配置
        .sheet(isPresented: $showHostEditor) {
            HostEditorView(host: nil) { savedHost in
                if let host = savedHost {
                    try? HostRepository.shared.save(host)
                    // 保存后自动创建 SSH 会话并连接
                    _ = appState.createSessionIfValid(for: host)
                }
            }
        }
        // 密码输入面板：SSH 连接需要密码或密钥口令时弹出
        .sheet(isPresented: $appState.showPasswordInput) {
            if let session = appState.currentSession {
                PasswordInputSheet(session: session)
            }
        }
        // ========== Alert 警告框 ==========
        // 主机密钥首次验证确认
        .alert("Host Key Verification", isPresented: $appState.showHostKeyConfirm) {
            Button("Trust", role: .none) {
                appState.currentSession?.sendHostKeyResponse(accept: true)
            }
            Button("Cancel", role: .cancel) {
                appState.currentSession?.sendHostKeyResponse(accept: false)
            }
        } message: {
            if case .waitingForHostKeyConfirm(let fingerprint) = appState.currentSession?.state {
                Text("The authenticity of host '\(appState.currentSession?.host.hostname ?? "")' can't be established.\n\nFingerprint: \(fingerprint ?? "Unknown")\n\nAre you sure you want to continue connecting?")
            } else {
                Text("Do you trust this host?")
            }
        }
        // 主机密钥变更警告（可能的安全问题）
        .alert("⚠️ Host Key Changed", isPresented: $appState.showHostKeyChangedAlert) {
            Button("Fix & Reconnect", role: .destructive) {
                appState.fixHostKeyAndReconnect()
            }
            Button("Cancel", role: .cancel) {
                appState.dismissHostKeyChangedAlert()
            }
        } message: {
            let hostname = appState.hostKeyChangedHost?.hostname ?? "unknown"
            Text("The host key for '\(hostname)' has changed.\n\nThis could mean:\n• The server was reinstalled\n• The SSH key was regenerated\n• Possible security issue\n\nClick 'Fix & Reconnect' to remove the old key and try again.")
        }
        // 私钥文件权限错误警告
        .alert("🔐 Private Key Permission Error", isPresented: $appState.showUnprotectedKeyAlert) {
            Button("Import & Reconnect", role: .destructive) {
                appState.fixUnprotectedKeyAndReconnect()
            }
            Button("Cancel", role: .cancel) {
                appState.dismissUnprotectedKeyAlert()
            }
        } message: {
            let keyPath = appState.unprotectedKeyPath ?? "unknown"
            Text("The private key '\(keyPath)' has insecure permissions.\n\nSSH requires private keys to be readable only by the owner.\n\nClick 'Import & Reconnect' to copy the key into KeyTerm's storage with safe permissions (the original file is unchanged).")
        }
        // 连接验证失败警告（如主机名为空、端口无效等）
        .alert("Unable to Connect", isPresented: $appState.showConnectionValidationAlert) {
            Button("OK", role: .cancel) {
                appState.dismissConnectionValidationAlert()
            }
        } message: {
            Text(appState.connectionValidationMessage ?? "Please check the host settings.")
        }
    }

}


// MARK: - 密码输入面板

/// 密码/密钥口令输入面板
///
/// 当 SSH 连接需要密码认证或私钥口令时弹出。
/// 根据 `SSHSession.state` 动态调整显示内容：
/// - `waitingForPassword`：显示密码输入界面
/// - `waitingForPassphrase`：显示私钥口令输入界面
///
/// 支持"保存到 Keychain"选项，勾选后密码将安全存储，
/// 下次连接时自动填充（参见 `SSHSession` 的 Keychain 自动填充逻辑）。
///
/// - Note: 取消操作会断开当前 SSH 会话。
struct PasswordInputSheet: View {
    /// 关联的 SSH 会话（用于获取状态和发送密码）
    let session: SSHSession

    /// SwiftUI 环境变量：关闭 Sheet 的动作
    @Environment(\.dismiss) private var dismiss

    /// 用户输入的密码/口令
    @State private var password = ""

    /// 是否勾选"保存到 Keychain"
    @State private var rememberPassword = false

    var body: some View {
        ZStack {
            // 微妙的渐变背景
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .windowBackgroundColor).opacity(0.95)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                // 头部：图标和标题
                VStack(spacing: 12) {
                    // 动画脉冲图标（根据认证类型切换）
                    Image(systemName: iconName)
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.cyan.opacity(0.8))
                        .symbolEffect(.pulse)

                    // 主标题（密码认证 / 私钥口令）
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))

                    // 副标题（连接字符串或密钥路径）
                    Text(subtitle)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                VStack(spacing: 16) {
                    // 密码输入框（安全文本域，按 Enter 提交）
                    SecureField("", text: $password, prompt: Text("Enter password").foregroundStyle(.tertiary))
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, design: .monospaced))
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.cyan.opacity(0.3), lineWidth: 1)
                                )
                        )
                        .frame(width: 320)
                        .onSubmit {
                            submit()
                        }

                    // "保存到 Keychain"复选框
                    Toggle(isOn: $rememberPassword) {
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                                .font(.caption)
                                .foregroundStyle(.cyan.opacity(0.7))
                            Text("Save to Keychain")
                                .font(.system(size: 13))
                        }
                    }
                    .toggleStyle(.checkbox)
                    .frame(width: 320, alignment: .leading)
                }

                // 操作按钮区
                HStack(spacing: 12) {
                    // 取消按钮：断开 SSH 会话并关闭面板
                    Button {
                        session.disconnect()
                        dismiss()
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 13, weight: .medium))
                            .frame(minWidth: 80)
                    }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )

                    // 连接按钮：提交密码并关闭面板
                    Button {
                        submit()
                    } label: {
                        Text("Connect")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(minWidth: 80)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(password.isEmpty ? Color.gray.opacity(0.3) : Color.cyan)
                    )
                    .foregroundStyle(password.isEmpty ? Color.secondary : Color.white)
                }
                .padding(.top, 8)
            }
            .padding(32)
        }
        .frame(width: 450, height: 340)
    }

    // MARK: - 计算属性

    /// 图标名称：根据会话状态选择不同的 SF Symbol
    ///
    /// - `waitingForPassphrase` → 盾牌锁图标
    /// - 其他（密码认证）→ 圆形锁图标
    private var iconName: String {
        switch session.state {
        case .waitingForPassphrase:
            return "lock.shield"
        default:
            return "lock.circle"
        }
    }

    /// 面板标题：根据会话状态显示不同文案
    ///
    /// - `waitingForPassphrase` → "Private Key Passphrase"
    /// - 其他 → "Authentication Required"
    private var title: String {
        switch session.state {
        case .waitingForPassphrase:
            return String(localized: "Private Key Passphrase")
        default:
            return String(localized: "Authentication Required")
        }
    }

    /// 面板副标题：显示密钥路径或连接字符串
    ///
    /// - `waitingForPassphrase` → 私钥文件路径
    /// - 其他 → `user@hostname:port`
    private var subtitle: String {
        switch session.state {
        case .waitingForPassphrase(let keyPath):
            return keyPath ?? String(localized: "Enter passphrase for private key")
        default:
            return session.host.connectionString
        }
    }

    // MARK: - 动作方法

    /// 提交密码/口令
    ///
    /// 根据会话状态调用不同的发送方法：
    /// - `waitingForPassphrase` → `sendPassphrase(_:forKeyPath:)`
    /// - 其他 → `sendPassword(_:)`
    ///
    /// 提交后自动关闭面板。
    private func submit() {
        // 设置是否记住凭据标志（SSHSession 会在连接成功后保存到 Keychain）
        session.rememberCredential = rememberPassword

        switch session.state {
        case .waitingForPassphrase(let keyPath):
            session.sendPassphrase(password, forKeyPath: keyPath)
        default:
            session.sendPassword(password)
        }
        dismiss()
    }
}

// MARK: - 侧边栏视图

/// 应用侧边栏导航视图
///
/// 使用 `List(selection:)` 实现分区导航，包含以下分区：
/// - **Library**：所有主机
/// - **Management**：SSH 密钥、代码片段
/// - **Tools**：会话录制、SFTP
///
/// 选中分区后，`AppState.selectedSidebarSection` 更新，
/// 驱动内容栏和详情栏显示对应的视图。
struct SidebarView: View {
    /// 全局应用状态，绑定侧边栏选中分区
    @State private var appState = AppState.shared

    var body: some View {
        List(selection: $appState.selectedSidebarSection) {
            // 资源库分区
            Section {
                SidebarItem(
                    icon: "server.rack",
                    title: "All Hosts",
                    iconColor: .green,
                    isSelected: appState.selectedSidebarSection == .allHosts
                )
                .tag(SidebarSection.allHosts)
            } header: {
                Text("Library")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }

            // 管理分区
            Section {
                SidebarItem(
                    icon: "key.fill",
                    title: "SSH Keys",
                    iconColor: .cyan,
                    isSelected: appState.selectedSidebarSection == .keys
                )
                .tag(SidebarSection.keys)

                SidebarItem(
                    icon: "apple.terminal",
                    title: "Snippets",
                    iconColor: .purple,
                    isSelected: appState.selectedSidebarSection == .snippets
                )
                .tag(SidebarSection.snippets)
            } header: {
                Text("Management")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }

            // 工具分区
            Section {
                SidebarItem(
                    icon: "waveform",
                    title: "Recordings",
                    iconColor: .orange,
                    isSelected: appState.selectedSidebarSection == .recordings
                )
                .tag(SidebarSection.recordings)

                SidebarItem(
                    icon: "arrow.left.arrow.right",
                    title: "SFTP",
                    iconColor: .teal,
                    isSelected: appState.selectedSidebarSection == .sftp
                )
                .tag(SidebarSection.sftp)
            } header: {
                Text("Tools")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("KeyTerm")
    }
}

// MARK: - 侧边栏条目

/// 侧边栏导航条目辅助视图
///
/// 渲染单个侧边栏条目，包含图标和标题文本。
/// 选中状态下图标颜色更鲜明。
struct SidebarItem: View {
    /// SF Symbol 图标名称
    let icon: String

    /// 条目标题（支持本地化）
    let title: LocalizedStringKey

    /// 图标颜色
    let iconColor: Color

    /// 是否为当前选中状态
    let isSelected: Bool

    /// 鼠标悬停状态（预留，当前未使用特殊悬停效果）
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            // 条目图标（选中时不透明度为 1.0，未选中时为 0.7）
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(iconColor.opacity(isSelected ? 1.0 : 0.7))
                .frame(width: 20)

            // 条目标题
            Text(title)
                .font(.system(size: 13))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle()) // 扩大点击区域
    }
}

// MARK: - 终端容器视图

/// 终端容器视图
///
/// 管理所有活跃的终端会话，包含：
/// - **标签栏**（`SessionTabBar`）：多会话标签切换
/// - **终端 ZStack**：所有终端视图堆叠，通过 opacity 控制可见性
/// - **空状态**（`EmptyStateView`）：无活跃会话时的引导页
///
/// ZStack 策略确保所有终端始终存在于视图树中，
/// 即使不可见也能持续接收 SSH 输出数据，避免切换标签时丢失内容。
struct TerminalContainerView: View {
    /// 全局应用状态
    @State private var appState = AppState.shared

    /// 添加新主机的回调闭包
    var onAddHost: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 标签栏（仅在有活跃会话时显示）
            if !appState.sessions.isEmpty {
                SessionTabBar(onAddHost: onAddHost)
            }

            // 终端视图区域
            if appState.sessions.isEmpty {
                // 无活跃会话：显示空状态引导页
                EmptyStateView(onAddHost: onAddHost)
            } else {
                // 使用 ZStack 堆叠所有终端，仅选中的可见可交互
                ZStack {
                    ForEach(appState.sessions) { session in
                        let isSelected = appState.currentSession?.id == session.id
                        TerminalSessionView(session: session, isFocused: isSelected)
                            .opacity(isSelected ? 1 : 0)          // 非选中终端透明
                            .allowsHitTesting(isSelected)          // 非选中终端禁止交互
                    }
                }
            }
        }
    }
}

// MARK: - 终端会话视图

/// 单个终端会话视图
///
/// 包含三个层次：
/// 1. **SwiftTermView**：终端渲染视图（始终在视图树中，接收 SSH 输出）
/// 2. **ConnectionProgressPanel**：连接进度覆盖层（首次连接成功前显示）
/// 3. **SessionStatusBar**：底部状态栏（连接状态、录制指示、重连按钮）
///
/// 使用 `hasConnected` 状态控制连接进度面板的显示/隐藏。
/// 一旦连接成功（`state == .connected`），进度面板永久消失，
/// 即使后续断线重连也不再显示。
///
/// - Note: `isFocused` 参数控制终端是否获取键盘焦点，
///   在多标签场景中只有当前选中的终端才会获取焦点。
struct TerminalSessionView: View {
    /// 关联的 SSH 会话
    let session: SSHSession

    /// 是否为当前焦点终端（接收键盘输入）
    var isFocused: Bool = true

    /// 全局应用状态（获取主题和字体设置）
    @State private var appState = AppState.shared

    /// 终端是否曾经成功连接过（一旦为 true，永不回退为 false）
    @State private var hasConnected = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 终端视图：始终保持在视图树中以接收 SSH 输出
                SwiftTermView(
                    session: session,
                    theme: appState.selectedTheme,
                    font: appState.terminalFont,
                    isFocused: isFocused && hasConnected
                )

                // 连接进度面板：覆盖在终端上方，首次连接成功后消失
                if !hasConnected {
                    ConnectionProgressPanel(session: session)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: hasConnected)
            // 监听会话状态变化，首次 connected 时标记已连接
            .onChange(of: session.state) { _, newState in
                if case .connected = newState {
                    hasConnected = true
                }
            }
            // 视图出现时检查是否已经连接（处理恢复场景）
            .onAppear {
                if case .connected = session.state {
                    hasConnected = true
                }
            }

            // 底部会话状态栏
            SessionStatusBar(session: session)
        }
    }
}

// MARK: - 连接进度面板

/// SSH 连接进度面板（覆盖在终端上方）
///
/// 在 SSH 首次连接成功之前显示，提供视觉反馈：
/// - **主机信息**：图标、名称、连接字符串
/// - **旋转光环动画**：双层旋转弧线 + 脉冲内环
/// - **步骤时间线**：实时显示连接过程的每个阶段（DNS、TCP、认证等）
/// - **底部动画点**：三个循环闪烁的加载指示点
///
/// 数据源来自 `SSHSession.connectionLog`，包含所有连接步骤的实时状态。
///
/// - Note: 面板背景色匹配深色终端主题，确保视觉一致性。
struct ConnectionProgressPanel: View {
    /// 关联的 SSH 会话（获取连接日志和主机信息）
    let session: SSHSession

    /// 辉光脉冲动画状态
    @State private var glowPulse = false

    /// 旋转光环角度
    @State private var ringRotation: Double = 0

    /// 加载指示点计数（0~3 循环）
    @State private var dotCount = 0

    /// 加载指示点动画定时器（每 0.5 秒触发）
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            // 深色背景（匹配终端风格）
            Color(red: 0.06, green: 0.06, blue: 0.08)

            // 呼吸式径向辉光背景
            RadialGradient(
                colors: [Color.cyan.opacity(glowPulse ? 0.07 : 0.02), Color.clear],
                center: .center,
                startRadius: 20,
                endRadius: 300
            )
            .animation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true), value: glowPulse)

            VStack(spacing: 0) {
                Spacer()

                // 主机信息区块（图标 + 名称 + 连接字符串）
                VStack(spacing: 20) {
                    // 带旋转光环的动画图标
                    ZStack {
                        // 外层旋转弧线（顺时针，占 30%）
                        Circle()
                            .trim(from: 0, to: 0.3)
                            .stroke(
                                Color.cyan.opacity(0.4),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                            )
                            .frame(width: 88, height: 88)
                            .rotationEffect(.degrees(ringRotation))

                        // 第二层旋转弧线（逆时针，占 20%，速度较慢）
                        Circle()
                            .trim(from: 0, to: 0.2)
                            .stroke(
                                Color.cyan.opacity(0.2),
                                style: StrokeStyle(lineWidth: 1, lineCap: .round)
                            )
                            .frame(width: 96, height: 96)
                            .rotationEffect(.degrees(-ringRotation * 0.7))

                        // 静态背景圆（半透明填充）
                        Circle()
                            .fill(Color.cyan.opacity(0.06))
                            .frame(width: 72, height: 72)

                        // 脉冲内环（呼吸式缩放）
                        Circle()
                            .stroke(Color.cyan.opacity(glowPulse ? 0.3 : 0.1), lineWidth: 1)
                            .frame(width: 72, height: 72)
                            .scaleEffect(glowPulse ? 1.05 : 1.0)

                        // 主机图标
                        HostIconView(iconName: session.host.iconName, size: 32)
                            .foregroundStyle(Color.cyan.opacity(0.9))
                    }

                    // 主机名称和连接字符串
                    VStack(spacing: 6) {
                        Text(session.host.displayName)
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)

                        Text(session.host.connectionString)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                }
                .padding(.bottom, 40)

                // 连接步骤时间线列表
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(session.connectionLog.entries.enumerated()), id: \.element.id) { index, entry in
                        ConnectionStepRow(entry: entry, isLast: index == session.connectionLog.entries.count - 1)
                            .transition(.asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }
                .frame(width: 340)
                .animation(.easeOut(duration: 0.3), value: session.connectionLog.entries.count)

                Spacer()

                // 底部加载提示（连接活跃时显示）
                if session.connectionLog.isActive {
                    HStack(spacing: 6) {
                        Text("Establishing secure connection")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.2))

                        // 三个循环闪烁的加载指示点
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                Circle()
                                    .fill(Color.cyan.opacity(i < dotCount ? 0.5 : 0.1))
                                    .frame(width: 4, height: 4)
                                    .animation(.easeInOut(duration: 0.3), value: dotCount)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .onAppear {
            // 启动辉光脉冲动画
            glowPulse = true
            // 启动旋转光环动画（3 秒一圈，永不停止）
            withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) {
                ringRotation = 360
            }
        }
        .onReceive(timer) { _ in
            // 更新加载指示点：0 → 1 → 2 → 3 → 1 循环
            if session.connectionLog.isActive {
                dotCount = (dotCount % 3) + 1
            }
        }
    }
}

// MARK: - 连接步骤条目

/// 连接步骤时间线条目视图
///
/// 渲染单个连接步骤的状态，包含：
/// - **时间线指示器**：状态圆点（进行中=脉冲青色，已完成=绿色勾，失败=红色叉）
/// - **连接线**：连接相邻步骤的竖线（非末尾步骤显示）
/// - **内容**：步骤描述文本和时间戳
///
/// - Note: 进行中的步骤有呼吸式脉冲动画效果。
struct ConnectionStepRow: View {
    /// 连接日志条目数据
    let entry: ConnectionLog.Entry

    /// 是否为列表中的最后一个条目（控制连接线显示）
    let isLast: Bool

    /// 脉冲动画状态（仅进行中的步骤使用）
    @State private var dotPulse = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // 时间线指示器（状态圆点 + 连接线）
            VStack(spacing: 0) {
                // 状态圆点
                ZStack {
                    switch entry.status {
                    case .inProgress:
                        // 进行中：脉冲外环 + 发光内核
                        Circle()
                            .fill(Color.cyan.opacity(dotPulse ? 0.3 : 0.1))
                            .frame(width: 18, height: 18)
                            .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: dotPulse)

                        Circle()
                            .fill(Color.cyan)
                            .frame(width: 8, height: 8)
                            .shadow(color: Color.cyan.opacity(0.6), radius: 4)

                    case .completed:
                        // 已完成：根据阶段显示绿色勾或红色叉
                        if entry.phase == .failed {
                            // 完成但阶段为失败（如认证失败后的清理步骤）
                            Circle()
                                .fill(Color.red.opacity(0.15))
                                .frame(width: 18, height: 18)
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.red)
                        } else {
                            // 正常完成
                            Circle()
                                .fill(Color.green.opacity(0.15))
                                .frame(width: 18, height: 18)
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.green)
                        }

                    case .failed:
                        // 失败：红色叉
                        Circle()
                            .fill(Color.red.opacity(0.15))
                            .frame(width: 18, height: 18)
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.red)
                    }
                }
                .frame(width: 18, height: 18)

                // 连接线（非末尾步骤显示）
                if !isLast {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 1, height: 20)
                }
            }

            // 步骤内容（描述文本 + 时间戳）
            VStack(alignment: .leading, spacing: 3) {
                // 步骤描述
                Text(entry.message)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(textColor)

                // 时间戳
                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.2))
            }
            .padding(.top, -1)

            Spacer()
        }
        .onAppear {
            // 进行中的步骤启动脉冲动画
            if entry.status == .inProgress {
                dotPulse = true
            }
        }
    }

    /// 步骤描述文本颜色
    ///
    /// - 进行中 → 青色
    /// - 已完成（正常）→ 半透明白色
    /// - 已完成（失败阶段）→ 红色
    /// - 失败 → 红色
    private var textColor: Color {
        switch entry.status {
        case .inProgress: return Color.cyan
        case .completed:
            return entry.phase == .failed ? .red : Color.white.opacity(0.5)
        case .failed: return .red
        }
    }

    /// 连接线颜色
    ///
    /// 与文本颜色对应，但透明度更低
    private var lineColor: Color {
        switch entry.status {
        case .inProgress: return Color.cyan.opacity(0.2)
        case .completed:
            return entry.phase == .failed ? Color.red.opacity(0.2) : Color.green.opacity(0.2)
        case .failed: return Color.red.opacity(0.2)
        }
    }
}

// MARK: - 会话状态栏

/// 会话底部状态栏
///
/// 显示当前 SSH 会话的连接状态和操作按钮：
/// - **状态指示灯**：彩色圆点（绿色=已连接，琥珀色=连接中，灰色=已断开，红色=失败）
/// - **状态文本**：描述当前连接状态
/// - **录制指示器**：会话录制进行中时显示 REC 标记（可点击停止）
/// - **SSH 徽章**：已连接时显示 SSH 协议标识
/// - **重连按钮**：断开或失败后显示重连选项
///
/// - Note: 连接中状态有脉冲动画效果，增强视觉反馈。
struct SessionStatusBar: View {
    /// 关联的 SSH 会话
    let session: SSHSession

    /// 脉冲动画状态（连接中时激活）
    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: 12) {
            // 状态指示灯（圆点 + 辉光 + 脉冲动画）
            ZStack {
                // 外层辉光
                Circle()
                    .fill(statusColor.opacity(0.2))
                    .frame(width: 16, height: 16)
                    .blur(radius: 4)

                // 连接中：扩散脉冲环
                if session.isConnecting {
                    Circle()
                        .fill(statusColor.opacity(0.3))
                        .frame(width: 14, height: 14)
                        .scaleEffect(isPulsing ? 1.5 : 0.8)
                        .opacity(isPulsing ? 0 : 0.8)
                        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false), value: isPulsing)
                }

                // 核心状态圆点
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
            }
            .animation(.easeInOut(duration: 0.3), value: statusColor)
            // 连接状态变化时更新脉冲动画
            .onChange(of: session.isConnecting) { _, isConnecting in
                isPulsing = isConnecting
            }
            .onAppear {
                isPulsing = session.isConnecting
            }

            // 状态描述文本
            Text(statusText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer()

            // 录制指示器（连接中且正在录制时显示）
            if case .connected = session.state, session.isRecording {
                Button {
                    // 点击停止录制
                    _ = session.stopRecording()
                    NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
                } label: {
                    HStack(spacing: 4) {
                        // 红色脉冲圆点
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .fill(Color.red.opacity(0.3))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect(1.3)
                                    .opacity(1)
                                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: session.isRecording)
                            )
                        Text("REC")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.red.opacity(0.15))
                    )
                }
                .buttonStyle(.plain)
                .help("Recording in progress (auto). Click to stop.")
            }

            // SSH 协议徽章（已连接时显示）
            if case .connected = session.state {
                Text("SSH")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.cyan.opacity(0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.cyan.opacity(0.1))
                    )
            }

            // 重连按钮（断开或失败后显示）
            if shouldShowReconnect {
                Button {
                    session.reconnect()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("Reconnect")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.cyan.opacity(0.15))
                )
                .foregroundStyle(.cyan)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // 状态栏背景（半透明 + 状态色渐变）
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.5))
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.clear, statusColor.opacity(0.05)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
        )
        // 顶部分隔线
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .top
        )
    }

    /// 状态指示灯颜色
    ///
    /// 根据 SSH 会话状态返回对应的颜色：
    /// - `connected` → 终端绿
    /// - `connecting`/等待认证 → 琥珀色
    /// - `disconnected`/`disconnecting` → 半透明灰色
    /// - `failed` → 柔和红色
    private var statusColor: Color {
        switch session.state {
        case .connected:
            return Color(red: 0.2, green: 0.9, blue: 0.6) // 终端绿
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return Color(red: 1.0, green: 0.8, blue: 0.0) // 琥珀色
        case .disconnected, .disconnecting:
            return Color.secondary.opacity(0.5)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3) // 柔和红色
        }
    }

    /// 状态描述文本
    ///
    /// 根据 SSH 会话状态返回对应的可读描述
    private var statusText: String {
        switch session.state {
        case .connected:
            return "● \(session.host.hostname)"
        case .connecting:
            return String(localized: "⟳ Establishing connection...")
        case .waitingForPassword:
            return String(localized: "🔐 Authentication required")
        case .waitingForPassphrase:
            return String(localized: "🔑 Passphrase required")
        case .waitingForHostKeyConfirm:
            return String(localized: "⚠️  Host key verification")
        case .disconnected:
            return String(localized: "○ Disconnected")
        case .disconnecting:
            return String(localized: "○ Closing connection...")
        case .failed(let error):
            return "✗ \(error.localizedDescription)"
        }
    }

    /// 是否显示重连按钮
    ///
    /// 仅在断开或失败状态下显示
    private var shouldShowReconnect: Bool {
        switch session.state {
        case .disconnected, .failed:
            return true
        default:
            return false
        }
    }
}

// MARK: - 会话标签栏

/// 会话标签栏
///
/// 水平排列所有活跃的 SSH 会话标签，支持：
/// - **标签切换**：点击标签切换当前活跃终端
/// - **关闭标签**：鼠标悬停或选中时显示关闭按钮
/// - **代码片段菜单**：快速发送预定义命令到当前终端
/// - **SFTP 按钮**：为当前会话的主机打开 SFTP 会话
/// - **添加标签按钮**：打开主机编辑器创建新会话
///
/// - Note: 代码片段列表通过 `NotificationCenter` 监听 `.snippetsDidChange`
///   通知来刷新。
struct SessionTabBar: View {
    /// 全局应用状态
    @State private var appState = AppState.shared

    /// 已加载的代码片段列表
    @State private var snippets: [Snippet] = []

    /// 添加新主机的回调闭包
    var onAddHost: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            // 标签滚动区域
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(appState.sessions.enumerated()), id: \.element.id) { index, session in
                        SessionTab(
                            session: session,
                            isSelected: appState.selectedSessionIndex == index,
                            onSelect: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    appState.selectedSessionIndex = index
                                }
                            },
                            onClose: {
                                appState.removeSession(at: index)
                            }
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Divider()
                .frame(height: 20)
                .padding(.vertical, 8)

            // 代码片段下拉菜单
            Menu {
                if snippets.isEmpty {
                    Text("No snippets")
                        .foregroundStyle(.secondary)
                } else {
                    // 列出所有代码片段，点击发送到当前终端
                    ForEach(snippets) { snippet in
                        Button {
                            sendSnippet(snippet)
                        } label: {
                            Label(snippet.title, systemImage: "terminal")
                        }
                    }

                    Divider()
                }

                // 管理代码片段入口
                Button {
                    appState.selectedSidebarSection = .snippets
                } label: {
                    Label("Manage Snippets...", systemImage: "gear")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "apple.terminal")
                        .font(.system(size: 11, weight: .medium))
                    Text("Snippets")
                        .font(.system(size: 11, weight: .medium))
                    // 代码片段数量徽章
                    if !snippets.isEmpty {
                        Text("\(snippets.count)")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(Color.purple.opacity(0.8))
                            )
                    }
                }
                .foregroundStyle(.purple)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.purple.opacity(0.08))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Send snippets to terminal")
            .onAppear {
                loadSnippets()
            }

            // SFTP 按钮：为当前会话的主机打开 SFTP
            Button {
                if let session = appState.currentSession {
                    _ = appState.createSFTPSession(for: session.host)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .medium))
                    Text("SFTP")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.teal)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.teal.opacity(0.08))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Open SFTP for current host")
            .disabled(appState.currentSession == nil || !appState.currentSession!.isConnected)

            Divider()
                .frame(height: 20)
                .padding(.vertical, 8)

            // 添加新标签按钮
            Button {
                onAddHost()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
        }
        // 监听代码片段变更通知，刷新列表
        .onReceive(NotificationCenter.default.publisher(for: .snippetsDidChange)) { _ in
            loadSnippets()
        }
        // 标签栏背景
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.primary.opacity(0.02), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
        )
        // 底部分隔线
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .bottom
        )
    }

    // MARK: - 数据操作

    /// 从数据库加载所有代码片段
    private func loadSnippets() {
        snippets = (try? SnippetRepository.shared.getAll()) ?? []
    }

    /// 发送代码片段到当前活跃终端
    ///
    /// 执行步骤：
    /// 1. 更新代码片段的最后使用时间
    /// 2. 使用当前主机信息渲染模板变量
    /// 3. 将渲染后的命令写入 SSH 会话
    ///
    /// - Parameter snippet: 要发送的代码片段
    private func sendSnippet(_ snippet: Snippet) {
        guard let session = appState.currentSession else { return }

        // 更新最后使用时间
        try? SnippetRepository.shared.updateLastUsed(snippet)

        // 渲染模板变量（如 {{host}}、{{user}} 等）并发送
        let command = snippet.render(with: session.host)
        session.write(command)
    }
}

// MARK: - 单个会话标签

/// 单个会话标签视图
///
/// 渲染标签栏中的一个标签，包含：
/// - **状态指示灯**：小彩色圆点（颜色同 SessionStatusBar）
/// - **会话标题**：等宽字体显示
/// - **关闭按钮**：鼠标悬停或选中时显示
///
/// 支持点击选择和悬停高亮效果。
/// 选中状态有边框高亮和背景色变化。
struct SessionTab: View {
    /// 关联的 SSH 会话
    let session: SSHSession

    /// 是否为当前选中的标签
    let isSelected: Bool

    /// 选中回调
    let onSelect: () -> Void

    /// 关闭回调
    let onClose: () -> Void

    /// 鼠标悬停状态
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            // 状态指示灯（带辉光效果）
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.3))
                    .frame(width: 12, height: 12)
                    .blur(radius: 2)

                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
            }

            // 会话标题
            Text(session.title)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)

            // 关闭按钮（悬停或选中时显示）
            if isHovering || isSelected {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        // 标签背景（选中/悬停/默认三种状态）
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(tabBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isSelected ? statusColor.opacity(0.3) : Color.clear,
                            lineWidth: 1
                        )
                )
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .onTapGesture(perform: onSelect)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
    }

    /// 状态指示灯颜色（与 SessionStatusBar 保持一致）
    private var statusColor: Color {
        switch session.state {
        case .connected:
            return Color(red: 0.2, green: 0.9, blue: 0.6)
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return Color(red: 1.0, green: 0.8, blue: 0.0)
        case .disconnected, .disconnecting:
            return Color.secondary.opacity(0.5)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        }
    }

    /// 标签背景颜色
    ///
    /// 三种状态：
    /// - 选中 → 80% 不透明度的控件背景色
    /// - 悬停 → 40% 不透明度的控件背景色
    /// - 默认 → 完全透明
    private var tabBackground: Color {
        if isSelected {
            return Color(nsColor: .controlBackgroundColor).opacity(0.8)
        } else if isHovering {
            return Color(nsColor: .controlBackgroundColor).opacity(0.4)
        } else {
            return Color.clear
        }
    }
}

// MARK: - 空状态视图

/// 无活跃会话时的空状态引导页
///
/// 当没有任何终端会话时显示，包含：
/// - **网格背景**：微妙的网格线图案
/// - **终端图标**：带旋转渐变边框的呼吸式动画图标
/// - **提示文案**：引导用户创建新连接
/// - **添加主机按钮**：主要操作入口
/// - **快捷键提示**：显示 Cmd+N 快捷键
struct EmptyStateView: View {
    /// 全局应用状态
    @State private var appState = AppState.shared

    /// 添加新主机的回调闭包
    var onAddHost: () -> Void

    /// 图标旋转动画状态
    @State private var animateIcon = false

    var body: some View {
        ZStack {
            // 微妙的网格线背景图案
            GeometryReader { geometry in
                Path { path in
                    let spacing: CGFloat = 40
                    // 竖线
                    for x in stride(from: 0, through: geometry.size.width, by: spacing) {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                    // 横线
                    for y in stride(from: 0, through: geometry.size.height, by: spacing) {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.03), lineWidth: 0.5)
            }

            VStack(spacing: 24) {
                // 带旋转渐变边框的终端图标
                ZStack {
                    // 渐变旋转圆环（20 秒一圈，永不停止）
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.5), Color.cyan.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(animateIcon ? 360 : 0))
                        .animation(.linear(duration: 20).repeatForever(autoreverses: false), value: animateIcon)

                    // 终端图标（带呼吸动画效果）
                    Image(systemName: "terminal.fill")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.8), Color.cyan.opacity(0.5)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .symbolEffect(.breathe)
                }
                .padding(.bottom, 8)

                // 提示文案
                VStack(spacing: 8) {
                    Text("No Active Sessions")
                        .font(.system(size: 24, weight: .semibold))

                    Text("Connect to a server to get started")
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // 操作按钮区
                VStack(spacing: 12) {
                    // 主操作按钮：添加新主机
                    Button {
                        onAddHost()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 14))
                            Text("Add New Host")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.cyan, Color.cyan.opacity(0.8)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: Color.cyan.opacity(0.3), radius: 8, y: 4)
                        )
                    }
                    .buttonStyle(.plain)

                    // 快捷键提示
                    HStack(spacing: 4) {
                        Text("⌘N")
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                        Text("to add a new host")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.tertiary)
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
        .onAppear {
            // 启动图标旋转动画
            animateIcon = true
        }
    }
}

#Preview {
    ContentView()
}
