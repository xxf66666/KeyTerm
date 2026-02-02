//
//  AppState.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// =============================================================================
// 模块说明：全局应用状态管理
//
// AppState 是整个 KeyTerm 应用的核心状态容器，采用单例模式 + @Observable 宏实现
// 全局响应式数据绑定。它负责管理以下核心职责：
//   1. SSH 会话生命周期（创建、选中、移除、重连）
//   2. SFTP 会话生命周期（创建、选中、移除）
//   3. UI 弹窗状态（密码输入、主机密钥确认、私钥权限异常等）
//   4. 侧边栏导航选中状态
//   5. 终端外观偏好（主题、字体大小、语言）
//   6. 连接前验证逻辑
//
// 线程要求：标记为 @MainActor，所有属性修改和方法调用必须在主线程执行，
//           以确保 SwiftUI 视图能正确观察到状态变更。
//
// 关联类型：SSHSession, SFTPController, Host, TerminalTheme, SidebarSection
// =============================================================================

import SwiftUI

/// 全局应用状态单例，管理所有 SSH/SFTP 会话、UI 弹窗控制及终端外观偏好。
///
/// 采用 `@Observable` 宏实现 SwiftUI 数据驱动，所有属性变更自动触发视图刷新。
/// 必须在主线程（`@MainActor`）上访问，以保证 UI 一致性。
@Observable
@MainActor
final class AppState {
    /// 全局唯一实例，通过 `AppState.shared` 访问
    static let shared = AppState()

    // MARK: - SSH 会话管理

    /// 当前所有活跃的 SSH 会话列表，按创建顺序排列
    var sessions: [SSHSession] = []

    /// 当前选中的 SSH 会话索引，对应 `sessions` 数组下标；为 nil 表示无选中会话
    var selectedSessionIndex: Int?

    // MARK: - UI 弹窗状态

    /// 是否显示密码/密码短语输入弹窗（当 SSH 连接需要认证时触发）
    var showPasswordInput = false

    /// 是否显示主机密钥确认弹窗（首次连接未知主机时触发）
    var showHostKeyConfirm = false

    /// 是否显示主机密钥已变更警告弹窗（检测到中间人攻击风险时触发）
    var showHostKeyChangedAlert = false

    /// 触发主机密钥变更警告的主机对象，用于后续修复操作
    var hostKeyChangedHost: Host?

    /// 是否显示私钥权限不安全警告（密钥文件权限过于宽泛时触发）
    var showUnprotectedKeyAlert = false

    /// 权限不安全的私钥文件路径，用于提示用户修复
    var unprotectedKeyPath: String?

    /// 是否显示连接验证失败警告弹窗
    var showConnectionValidationAlert = false

    /// 连接验证失败的具体错误信息
    var connectionValidationMessage: String?

    // MARK: - 侧边栏导航状态

    /// 当前选中的侧边栏分区，控制主内容区域显示的模块
    var selectedSidebarSection: SidebarSection = .allHosts

    /// 当前选中的身份认证（Identity）ID，用于详情视图展示
    var selectedIdentityId: UUID?

    /// 当前选中的命令片段（Snippet）ID，用于详情视图展示
    var selectedSnippetId: UUID?

    /// 当前选中的录制记录（Recording）ID，用于详情视图展示
    var selectedRecordingId: UUID?

    // MARK: - SFTP 会话管理

    /// 当前所有活跃的 SFTP 会话列表
    var sftpSessions: [SFTPController] = []

    /// 当前选中的 SFTP 会话索引，对应 `sftpSessions` 数组下标
    var selectedSFTPSessionIndex: Int?

    // MARK: - 终端外观偏好

    /// 应用语言偏好设置，可选值："system"（跟随系统）、"en"（英文）、"zh-Hans"（简体中文）。
    /// 修改后自动持久化到 UserDefaults 并更新进程级语言环境。
    var appLanguage: String {
        didSet {
            UserDefaults.standard.set(appLanguage, forKey: "appLanguage")
            Self.applyProcessLanguage(appLanguage)
        }
    }

    /// 根据语言偏好解析出的 Locale 实例；当设置为 "system" 时返回 nil，使用系统默认
    var appLocale: Locale? {
        appLanguage == "system" ? nil : Locale(identifier: appLanguage)
    }

    /// 设置进程级语言环境，使 `String(localized:)` 和 Bundle 也能尊重用户的语言选择。
    ///
    /// - Parameter language: 语言标识符，"system" 表示恢复系统默认
    static func applyProcessLanguage(_ language: String) {
        if language == "system" {
            // 移除自定义语言覆盖，恢复系统默认
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            // 通过 AppleLanguages 键覆盖进程语言
            UserDefaults.standard.set([language], forKey: "AppleLanguages")
        }
    }

    /// 当前选中的终端主题 ID，修改后自动持久化到 UserDefaults
    var selectedThemeId: String {
        didSet {
            UserDefaults.standard.set(selectedThemeId, forKey: "selectedThemeId")
        }
    }

    /// 终端字体大小（单位：pt），修改后自动持久化到 UserDefaults
    var terminalFontSize: CGFloat {
        didSet {
            UserDefaults.standard.set(Double(terminalFontSize), forKey: "terminalFontSize")
        }
    }

    /// 根据 `selectedThemeId` 解析出的完整主题对象，供终端视图使用
    var selectedTheme: TerminalTheme {
        TerminalTheme.theme(for: selectedThemeId)
    }

    /// 根据 `terminalFontSize` 生成的等宽系统字体，供终端视图使用
    var terminalFont: NSFont {
        .monospacedSystemFont(ofSize: terminalFontSize, weight: .regular)
    }

    /// 认证状态的便捷访问器
    var authState: AuthState { AuthState.shared }

    /// 同步引擎的便捷访问器
    var syncEngine: SyncEngine { SyncEngine.shared }

    // MARK: - 初始化

    /// 私有初始化方法，从 UserDefaults 恢复持久化的偏好设置。
    /// 如果 UserDefaults 中无存储值，则使用合理的默认值。
    private init() {
        // 恢复语言偏好，默认跟随系统
        let storedLanguage = UserDefaults.standard.string(forKey: "appLanguage")
        self.appLanguage = storedLanguage ?? "system"

        // 恢复主题偏好，默认使用 Basic Black 主题
        let storedThemeId = UserDefaults.standard.string(forKey: "selectedThemeId")
        self.selectedThemeId = storedThemeId ?? TerminalTheme.defaultThemeId

        // 恢复字体大小偏好，默认 14pt
        let storedFontSize = UserDefaults.standard.double(forKey: "terminalFontSize")
        self.terminalFontSize = storedFontSize > 0 ? CGFloat(storedFontSize) : Constants.Terminal.defaultFontSize
    }

    // MARK: - SSH 会话生命周期

    /// 为指定主机创建一个新的 SSH 会话，并自动开始连接。
    ///
    /// 流程：
    /// 1. 实例化 SSHSession
    /// 2. 注册 `onStateChange` 回调以处理认证弹窗等状态转换
    /// 3. 将会话追加到 `sessions` 数组并选中
    /// 4. 调用 `session.connect()` 开始异步连接
    ///
    /// - Parameter host: 要连接的主机配置
    /// - Returns: 新创建的 SSHSession 实例
    func createSession(for host: Host) -> SSHSession {
        let session = SSHSession(host: host)

        // 注册状态变更回调，在主线程处理 UI 状态更新
        session.onStateChange = { [weak self] newState in
            Task { @MainActor in
                self?.handleSessionStateChange(session, newState: newState)
            }
        }

        sessions.append(session)
        selectedSessionIndex = sessions.count - 1

        // 立即开始连接（从 SwiftTermView.makeNSView 移到此处，
        // 避免 SwiftUI 重建视图时重复发起连接）
        session.connect()

        return session
    }

    /// 验证主机配置有效后创建 SSH 会话；验证失败时显示错误弹窗而不创建会话。
    ///
    /// - Parameter host: 要连接的主机配置
    /// - Returns: 验证通过时返回新的 SSHSession，验证失败返回 nil
    @discardableResult
    func createSessionIfValid(for host: Host) -> SSHSession? {
        if let message = validateConnection(for: host) {
            connectionValidationMessage = message
            showConnectionValidationAlert = true
            return nil
        }

        return createSession(for: host)
    }

    /// 移除指定索引的 SSH 会话，断开连接并更新选中索引。
    ///
    /// - Parameter index: 要移除的会话在 `sessions` 数组中的索引
    func removeSession(at index: Int) {
        guard sessions.indices.contains(index) else { return }

        let session = sessions[index]
        session.disconnect()
        sessions.remove(at: index)

        // 调整选中索引：如果超出范围则选中最后一个，列表为空则置 nil
        if let selected = selectedSessionIndex {
            if selected >= sessions.count {
                selectedSessionIndex = sessions.isEmpty ? nil : sessions.count - 1
            }
        }
    }

    /// 移除当前选中的 SSH 会话
    func removeCurrentSession() {
        guard let index = selectedSessionIndex else { return }
        removeSession(at: index)
    }

    /// 当前选中的 SSH 会话实例，索引无效时返回 nil
    var currentSession: SSHSession? {
        guard let index = selectedSessionIndex,
              sessions.indices.contains(index) else {
            return nil
        }
        return sessions[index]
    }

    // MARK: - SSH 会话状态处理

    /// 处理 SSH 会话状态变更，根据不同状态触发对应的 UI 响应。
    ///
    /// - Parameter session: 发生状态变更的 SSH 会话
    /// - Parameter newState: 新的会话状态
    private func handleSessionStateChange(_ session: SSHSession, newState: SSHSessionState) {
        switch newState {
        case .waitingForPassword:
            // SSH 服务端请求密码认证 -> 弹出密码输入框
            showPasswordInput = true

        case .waitingForPassphrase:
            // 私钥需要密码短语解锁 -> 弹出密码短语输入框（复用密码输入弹窗）
            showPasswordInput = true

        case .waitingForHostKeyConfirm:
            // 首次连接未知主机，需要用户确认主机密钥指纹 -> 弹出确认对话框
            showHostKeyConfirm = true

        case .connected:
            // 连接成功，关闭所有认证相关弹窗
            showPasswordInput = false
            showHostKeyConfirm = false

        case .failed(let error):
            // 连接失败，关闭认证弹窗并根据具体错误类型做特殊处理
            showPasswordInput = false
            showHostKeyConfirm = false

            // 处理主机密钥已变更错误（可能的中间人攻击，需要用户决策）
            if case .hostKeyChanged = error {
                print("[KeyTerm] Host key changed detected for: \(session.host.hostname)")
                hostKeyChangedHost = session.host
                showHostKeyChangedAlert = true
            }
            // 处理私钥权限不安全错误（文件权限过于宽泛，SSH 拒绝使用）
            if case .unprotectedPrivateKey(let keyPath) = error {
                print("[KeyTerm] Unprotected private key detected: \(keyPath ?? "unknown")")
                unprotectedKeyPath = keyPath
                showUnprotectedKeyAlert = true
            }

        default:
            // 其他状态（如 connecting、disconnected 等）无需额外 UI 处理
            break
        }
    }

    // MARK: - 连接前验证

    /// 在建立 SSH 连接前验证主机配置的有效性。
    ///
    /// 验证项目包括：
    /// 1. 主机名不能为空
    /// 2. 端口号必须在 1-65535 范围内
    /// 3. 如果配置了身份认证（Identity），验证其是否仍然有效：
    ///    - Identity 记录是否存在
    ///    - 密钥文件书签是否存在
    ///    - 书签能否正确解析为文件路径
    ///    - 文件是否实际存在于磁盘
    ///    - 文件是否可被沙盒访问
    ///
    /// - Parameter host: 待验证的主机配置
    /// - Returns: 验证失败时返回本地化的错误描述，通过时返回 nil
    func validateConnection(for host: Host) -> String? {
        let trimmedHost = host.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.isEmpty {
            return String(localized: "Hostname is required.")
        }

        if host.port < 1 || host.port > 65535 {
            return String(localized: "Port must be between 1 and 65535.")
        }

        // 验证关联的身份认证配置
        if let identityId = host.identityId {
            guard let identity = try? IdentityRepository.shared.get(id: identityId) else {
                return String(localized: "Selected identity no longer exists. Please reselect it.")
            }

            if identity.type == .keyfile {
                // 确保密钥文件书签数据存在
                guard identity.keyPathBookmark != nil else {
                    return String(localized: "Key file is missing. Please reselect the private key.")
                }

                // 确保书签能解析为有效的文件 URL
                guard let keyURL = try? IdentityRepository.shared.resolvePath(for: identity) else {
                    return String(localized: "Key file cannot be resolved. Please reselect the private key.")
                }

                // 确保密钥文件在磁盘上实际存在
                if !FileManager.default.fileExists(atPath: keyURL.path) {
                    return String(localized: "Key file not found at: \(keyURL.path)")
                }

                // 确保密钥文件在沙盒环境下可访问
                if !IdentityRepository.shared.validateKeyfile(for: identity) {
                    return String(localized: "Key file is not accessible. Please reselect the private key.")
                }
            }
        }

        return nil
    }

    /// 关闭连接验证失败的警告弹窗并清理状态
    func dismissConnectionValidationAlert() {
        connectionValidationMessage = nil
        showConnectionValidationAlert = false
    }

    // MARK: - 主机密钥变更处理

    /// 从 known_hosts 中移除旧的主机密钥并重新连接。
    ///
    /// 流程：
    /// 1. 调用系统 `/usr/bin/ssh-keygen -R <hostname>` 移除旧密钥
    /// 2. 如果移除成功且当前会话匹配，自动重连
    /// 3. 清理弹窗状态
    func fixHostKeyAndReconnect() {
        guard let host = hostKeyChangedHost else { return }

        // 使用系统 ssh-keygen 工具移除指定主机的旧密钥
        let hostname = host.hostname
        let hostIdentifier: String
        if host.port != 22 {
            hostIdentifier = "[\(hostname)]:\(host.port)"
        } else {
            hostIdentifier = hostname
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-R", hostIdentifier]

        // 抑制命令行输出
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()

            // ssh-keygen 成功退出后，尝试重连当前会话
            if process.terminationStatus == 0 {
                if let session = currentSession, session.host.id == host.id {
                    session.reconnect()
                }
            }
        } catch {
            print("Failed to remove host key: \(error)")
        }

        // 清理弹窗状态
        hostKeyChangedHost = nil
        showHostKeyChangedAlert = false
    }

    /// 关闭主机密钥变更警告弹窗，不执行修复操作
    func dismissHostKeyChangedAlert() {
        hostKeyChangedHost = nil
        showHostKeyChangedAlert = false
    }

    // MARK: - 私钥权限不安全处理

    /// 将权限不安全的私钥导入到应用内部存储（权限 0o600）并重新连接。
    ///
    /// 流程：
    /// 1. 根据 `unprotectedKeyPath` 查找对应的 Identity 记录
    /// 2. 通过安全书签访问源密钥文件
    /// 3. 调用 `PrivateKeyStore` 将密钥复制到 App Support/KeyTerm/Keys/ 目录（权限 0o600）
    /// 4. 为新位置的密钥创建安全书签并更新 Identity 记录
    /// 5. 触发当前会话重连
    func fixUnprotectedKeyAndReconnect() {
        guard let keyPath = unprotectedKeyPath else { return }
        do {
            // 查找与该路径匹配的 Identity 记录
            if let identity = try IdentityRepository.shared.findKeyfileIdentity(matchingPath: keyPath),
               let bookmark = identity.keyPathBookmark {
                var sourceName = identity.keyDisplayName
                // 在安全书签的访问范围内执行密钥导入
                let importedURL = try BookmarkManager.shared.withAccess(to: bookmark) { sourceURL in
                    sourceName = sourceName ?? sourceURL.lastPathComponent
                    return try PrivateKeyStore.shared.importKey(
                        from: sourceURL,
                        identityId: identity.id,
                        displayName: sourceName
                    )
                }

                // 为导入后的新位置创建安全书签，并更新数据库记录
                let newBookmark = try BookmarkManager.shared.createBookmark(for: importedURL)
                var updatedIdentity = identity
                updatedIdentity.keyPathBookmark = newBookmark
                if updatedIdentity.keyDisplayName == nil {
                    updatedIdentity.keyDisplayName = sourceName
                }
                try IdentityRepository.shared.update(updatedIdentity)

                // 重连当前会话以使用新的密钥路径
                if let session = currentSession {
                    session.reconnect()
                }
            } else {
                print("[KeyTerm] No matching identity for key path: \(keyPath)")
            }
        } catch {
            print("[KeyTerm] Failed to import key to app storage: \(error)")
        }

        // 清理弹窗状态
        unprotectedKeyPath = nil
        showUnprotectedKeyAlert = false
    }

    /// 关闭私钥权限不安全警告弹窗，不执行修复操作
    func dismissUnprotectedKeyAlert() {
        unprotectedKeyPath = nil
        showUnprotectedKeyAlert = false
    }
}

// MARK: - 侧边栏分区枚举

/// 侧边栏导航分区定义，决定主内容区域显示哪个功能模块。
enum SidebarSection: Hashable {
    /// 指定分组下的主机列表
    case group(UUID)
    /// 所有主机列表（默认视图）
    case allHosts
    /// 身份认证密钥管理
    case keys
    /// 命令片段管理
    case snippets
    /// 终端录制记录
    case recordings
    /// SFTP 文件传输
    case sftp
}

// MARK: - SFTP 会话管理扩展

/// AppState 的 SFTP 会话管理扩展，提供 SFTP 会话的创建、移除和访问功能。
///
/// SFTP 会话与 SSH 会话独立管理，拥有自己的列表和选中索引。
/// 创建 SFTP 会话时会自动切换侧边栏到 SFTP 分区。
extension AppState {
    /// 为指定主机创建一个新的 SFTP 会话并自动连接。
    ///
    /// - Parameter host: 要连接的主机配置
    /// - Returns: 新创建的 SFTPController 实例
    func createSFTPSession(for host: Host) -> SFTPController {
        let controller = SFTPController(host: host)
        sftpSessions.append(controller)
        selectedSFTPSessionIndex = sftpSessions.count - 1
        // 自动切换侧边栏到 SFTP 分区，方便用户查看
        selectedSidebarSection = .sftp
        controller.connect()
        return controller
    }

    /// 移除指定索引的 SFTP 会话，断开连接并更新选中索引。
    ///
    /// - Parameter index: 要移除的会话在 `sftpSessions` 数组中的索引
    func removeSFTPSession(at index: Int) {
        guard sftpSessions.indices.contains(index) else { return }
        let session = sftpSessions[index]
        session.disconnect()
        sftpSessions.remove(at: index)

        // 调整选中索引：如果超出范围则选中最后一个，列表为空则置 nil
        if let selected = selectedSFTPSessionIndex {
            if selected >= sftpSessions.count {
                selectedSFTPSessionIndex = sftpSessions.isEmpty ? nil : sftpSessions.count - 1
            }
        }
    }

    /// 当前选中的 SFTP 会话实例，索引无效时返回 nil
    var currentSFTPSession: SFTPController? {
        guard let index = selectedSFTPSessionIndex,
              sftpSessions.indices.contains(index) else {
            return nil
        }
        return sftpSessions[index]
    }
}
