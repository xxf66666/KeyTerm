//
//  SSHSession.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//
// ============================================================================
// SSH 会话管理模块
//
// 本文件是 SSH 连接的核心控制器，负责管理 SSH 会话的完整生命周期。
// 采用状态机模式驱动连接流程：
//
//   disconnected → connecting → [waitingForPassword/Passphrase/HostKey] → connected
//                                         ↓（失败时）
//                                       failed
//
// 主要职责：
//   1. 通过 PTYController 启动 SSH 子进程
//   2. 通过 PromptDetector 识别 SSH 交互提示（密码、密钥口令、主机指纹确认等）
//   3. 管理 Keychain 凭据的自动填充
//   4. 协调终端 I/O 数据流转（用户输入 → SSH 进程 → 终端输出）
//   5. 管理会话录制（SessionRecorder）
//
// 线程模型：
//   - 标记为 @MainActor，所有属性和状态变更均在主线程执行
//   - 提示检测（正则匹配）在独立的 promptQueue 后台队列执行，避免阻塞主线程
//   - Keychain 查询通过 Task.detached 在后台执行
// ============================================================================

import Foundation
import SwiftUI

// MARK: - SSH 会话状态枚举

/// SSH 会话的所有可能状态
///
/// 用于驱动 SSHSession 状态机的状态转换。UI 层监听状态变化以更新界面
/// （例如显示密码输入框、连接成功/失败提示等）。
enum SSHSessionState: Equatable, Sendable {
    /// 已断开连接（初始状态或断开后的状态）
    case disconnected
    /// 正在连接中（已启动 SSH 进程，等待响应）
    case connecting
    /// 等待用户输入密码（SSH 提示输入密码且 Keychain 中无保存凭据）
    case waitingForPassword
    /// 等待用户输入密钥口令（私钥被密码保护，Keychain 中无保存口令）
    /// - Parameter keyPath: 私钥文件路径（可能为 nil）
    case waitingForPassphrase(keyPath: String?)
    /// 等待用户确认主机密钥指纹（首次连接未知主机时触发）
    /// - Parameter fingerprint: 主机密钥指纹字符串（可能为 nil）
    case waitingForHostKeyConfirm(fingerprint: String?)
    /// 已成功建立连接（可进行终端交互）
    case connected
    /// 正在断开连接中
    case disconnecting
    /// 连接失败，附带具体错误信息
    /// - Parameter error: 具体的失败原因
    case failed(SSHSessionError)
}

// MARK: - SSH 会话错误枚举

/// SSH 会话中可能发生的错误类型
///
/// 每种错误对应不同的 SSH 连接失败场景，由 PromptDetector 检测到的
/// 输出内容或进程退出码触发。
enum SSHSessionError: Error, Equatable, Sendable {
    /// 连接被拒绝（远程主机拒绝连接，通常是端口未开放或防火墙阻止）
    case connectionRefused
    /// 连接超时（无法在限定时间内建立连接）
    case connectionTimeout
    /// 认证失败（密码错误或密钥不被接受）
    case authenticationFailed
    /// 远程主机密钥已变更（可能遭受中间人攻击，属严重安全警告）
    case hostKeyChanged
    /// 私钥文件权限不安全（文件权限过于宽松，SSH 拒绝使用）
    /// - Parameter keyPath: 权限不安全的私钥文件路径
    case unprotectedPrivateKey(keyPath: String?)
    /// SSH 进程异常退出
    /// - Parameter code: 进程退出码
    case processExitedUnexpectedly(code: Int32)
    /// PTY（伪终端）相关错误
    /// - Parameter message: 错误描述信息
    case ptyError(String)

    /// 返回本地化的错误描述文本
    var localizedDescription: String {
        switch self {
        case .connectionRefused:
            return String(localized: "Connection refused")
        case .connectionTimeout:
            return String(localized: "Connection timed out")
        case .authenticationFailed:
            return String(localized: "Authentication failed")
        case .hostKeyChanged:
            return String(localized: "Remote host identification has changed")
        case .unprotectedPrivateKey(let keyPath):
            if let path = keyPath {
                return String(localized: "Private key '\(path)' has insecure permissions")
            }
            return String(localized: "Private key has insecure permissions")
        case .processExitedUnexpectedly(let code):
            return String(localized: "Process exited with code \(code)")
        case .ptyError(let message):
            return String(localized: "PTY error: \(message)")
        }
    }
}

// MARK: - SSH 会话主类

/// SSH 连接会话管理器
///
/// 管理单个 SSH 连接的完整生命周期，包括连接建立、认证交互、数据传输和断开连接。
/// 每个 `SSHSession` 实例对应一个终端标签页。
///
/// **关联组件：**
/// - `PTYController`：底层伪终端控制器，负责 SSH 进程的启动和 I/O
/// - `PromptDetector`：提示检测器，通过正则匹配识别 SSH 交互提示
/// - `ConnectionLog`：连接日志记录器，记录连接进度供 UI 展示
/// - `SessionRecorder`：会话录制器，录制终端会话供回放
///
/// **线程要求：** 标记为 @MainActor，所有公开方法必须在主线程调用
@Observable
@MainActor
final class SSHSession: Identifiable {
    /// 会话唯一标识符（用于 Identifiable 协议和标签页区分）
    let id = UUID()

    /// 目标主机配置信息（包含地址、端口、用户名等）
    let host: Host

    /// 当前会话状态（驱动 UI 更新）
    private(set) var state: SSHSessionState = .disconnected

    /// 会话标题（显示在标签栏上，默认使用主机显示名称）
    var title: String

    /// 连接进度日志（用于在连接过程中向用户显示详细步骤）
    let connectionLog = ConnectionLog()

    /// PTY 控制器实例（管理伪终端和 SSH 子进程，断开连接时置为 nil）
    private var pty: PTYController?

    /// 提示检测器（通过正则扫描 SSH 输出以识别密码/口令/主机密钥等提示）
    private let promptDetector = PromptDetector()

    /// 提示检测专用后台队列
    ///
    /// 将正则匹配从主线程移至后台，避免阻塞 UI 渲染。
    /// 使用 .userInitiated QoS 以保证检测响应速度。
    private let promptQueue = DispatchQueue(label: "com.keyterm.prompt", qos: .userInitiated)

    /// 自上次检测到提示以来接收的字节数
    ///
    /// 用于判断连接是否已成功建立：当 SSH 输出超过一定字节数
    /// 且未检测到任何提示时，认为已进入 shell 环境。
    private var bytesReceivedSinceLastPrompt = 0

    /// 判定连接成功的字节数阈值
    ///
    /// 当从 SSH 进程收到的输出超过 64 字节且无提示时，
    /// 通常意味着远程 shell 的欢迎横幅/命令提示符已到达，
    /// 可以认为连接已成功建立。
    private static let connectedThreshold = 64

    /// 终端输出回调（数据从 SSH 进程传递到终端视图）
    ///
    /// 在 MainActor 上直接调用，保证低延迟的终端渲染。
    /// 由 SwiftTermView 设置此回调来接收数据。
    var onOutput: ((Data) -> Void)?

    /// 状态变更回调（通知外部状态机状态变化）
    var onStateChange: ((SSHSessionState) -> Void)?

    /// 是否记住凭据（用户在密码输入框中勾选"记住密码"时设为 true）
    var rememberCredential = false

    /// 会话录制器实例（未录制时为 nil）
    private(set) var recorder: SessionRecorder?

    /// 是否正在录制当前会话
    var isRecording: Bool {
        recorder?.isRecording ?? false
    }

    /// 初始化 SSH 会话
    /// - Parameter host: 目标主机配置
    init(host: Host) {
        self.host = host
        self.title = host.displayName
    }

    // MARK: - 连接管理

    /// 发起 SSH 连接
    ///
    /// 执行流程：
    /// 1. 检查当前状态，仅在断开或失败状态下允许连接
    /// 2. 重置提示检测器和字节计数器
    /// 3. 解析主机关联的身份认证信息（私钥）
    /// 4. 通过 SSHCommandBuilder 构建 SSH 命令参数
    /// 5. 创建 PTYController 并设置 I/O 回调
    /// 6. 启动 SSH 子进程
    func connect() {
        guard state == .disconnected || isFailedState else { return }

        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
        bytesReceivedSinceLastPrompt = 0
        connectionLog.start()
        connectionLog.addEntry(phase: .connecting, message: String(localized: "Connecting to \(host.hostname):\(host.port)..."))

        // 解析关联的身份认证信息（如有配置私钥）
        var identity: Identity?
        if let identityId = host.identityId {
            identity = try? IdentityRepository.shared.get(id: identityId)
        }

        // 通过 SSHCommandBuilder 构建 SSH 命令行参数
        let args = SSHCommandBuilder.buildArguments(for: host, identity: identity)

        // 创建 PTY 控制器
        let pty = PTYController()
        self.pty = pty

        // 设置数据接收回调
        // 注意：PTYController 已在内部调度到主线程，无需额外 Task 包装
        // 移除双重异步调度可减少每次回调约 0.2-0.5ms 的延迟
        pty.onDataReceived = { [weak self] data in
            self?.handleOutput(data)
        }

        // 设置进程退出回调
        pty.onProcessExit = { [weak self] exitCode in
            self?.handleProcessExit(exitCode)
        }

        // 启动 SSH 子进程
        do {
            try pty.start(
                path: SSHCommandBuilder.sshPath,
                arguments: args
            )
        } catch {
            state = .failed(.ptyError(error.localizedDescription))
            onStateChange?(state)
        }
    }

    /// 断开 SSH 连接
    ///
    /// 执行流程：
    /// 1. 停止会话录制（如正在录制）
    /// 2. 发送停止信号给 PTY 控制器
    /// 3. 清理 PTY 实例
    /// 4. 更新状态为 disconnected
    func disconnect() {
        guard state != .disconnected else { return }

        // 断开前停止自动录制
        if isRecording {
            _ = stopRecording()
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        }

        state = .disconnecting
        onStateChange?(state)

        pty?.stop()
        pty = nil

        state = .disconnected
        onStateChange?(state)
    }

    /// 重新连接（先断开再连接）
    func reconnect() {
        disconnect()
        connect()
    }

    // MARK: - 输入处理

    /// 将二进制数据写入终端（发送到 SSH 进程）
    /// - Parameter data: 要发送的数据
    func write(_ data: Data) {
        recorder?.recordInput(data)
        pty?.write(data)
    }

    /// 将字符串写入终端（发送到 SSH 进程）
    /// - Parameter string: 要发送的字符串（将转换为 UTF-8 编码）
    func write(_ string: String) {
        if let data = string.data(using: .utf8) {
            recorder?.recordInput(data)
        }
        pty?.write(string)
    }

    /// 发送命令片段到终端
    ///
    /// 命令片段支持变量模板替换（如 `{host}`、`{user}` 等），
    /// 通过 `snippet.render(with:)` 渲染后发送。
    /// - Parameters:
    ///   - snippet: 命令片段对象
    ///   - appendNewline: 是否在命令末尾追加换行符（自动执行）
    func sendSnippet(_ snippet: Snippet, appendNewline: Bool = false) {
        let command = snippet.render(with: host)
        if appendNewline {
            write(command + "\n")
        } else {
            write(command)
        }
    }

    /// 响应密码提示，发送密码
    ///
    /// 流程：
    /// 1. 若用户勾选了"记住密码"，将密码保存到 Keychain
    /// 2. 发送密码 + 换行符到 SSH 进程
    /// 3. 状态恢复为 connecting，等待后续响应
    /// - Parameter password: 用户输入的密码
    func sendPassword(_ password: String) {
        guard state == .waitingForPassword else { return }

        // 根据用户选择保存密码到 Keychain
        if rememberCredential {
            try? KeychainManager.shared.savePassword(password, for: host)
        }

        // 发送密码（SSH 密码输入以换行符结束）
        write(password + "\n")

        // 恢复连接中状态，继续等待后续输出
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// 响应密钥口令提示，发送口令
    ///
    /// 流程与 sendPassword 类似，但保存的是私钥口令而非主机密码。
    /// - Parameters:
    ///   - passphrase: 用户输入的私钥口令
    ///   - forKeyPath: 私钥文件路径（用于 Keychain 存储标识）
    func sendPassphrase(_ passphrase: String, forKeyPath keyPath: String?) {
        guard case .waitingForPassphrase = state else { return }

        // 根据用户选择保存口令到 Keychain
        if rememberCredential, let path = keyPath {
            try? KeychainManager.shared.savePassphrase(passphrase, forKeyPath: path)
        }

        // 发送口令 + 换行符
        write(passphrase + "\n")

        // 恢复连接中状态
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// 响应主机密钥确认提示
    ///
    /// 首次连接未知主机时，SSH 会提示用户确认主机密钥指纹。
    /// - Parameter accept: true 发送 "yes" 接受并继续连接，false 发送 "no" 并断开
    func sendHostKeyResponse(accept: Bool) {
        guard case .waitingForHostKeyConfirm = state else { return }

        write(accept ? "yes\n" : "no\n")

        if accept {
            state = .connecting
        } else {
            disconnect()
        }
        onStateChange?(state)
        promptDetector.clear()
    }

    /// 调整终端窗口大小
    ///
    /// 当用户调整窗口或终端视图尺寸时调用，
    /// 通过 PTY 的 TIOCSWINSZ ioctl 通知远程 shell 更新终端尺寸。
    /// - Parameters:
    ///   - cols: 列数（字符宽度）
    ///   - rows: 行数（字符高度）
    func resize(cols: UInt16, rows: UInt16) {
        recorder?.recordResize(cols: Int(cols), rows: Int(rows))
        pty?.setTerminalSize(cols: cols, rows: rows)
    }

    // MARK: - 会话录制

    /// 开始录制当前会话
    ///
    /// 创建 SessionRecorder 实例并启动录制，同时在数据库中保存录制元数据。
    /// 连接成功后会自动调用此方法开启录制。
    func startRecording() {
        guard recorder == nil else { return }
        let recordingId = UUID()
        let filePath = SessionRecordingRepository.newRecordingPath(id: recordingId)
        let cols = Int(pty?.terminalSize.cols ?? 80)
        let rows = Int(pty?.terminalSize.rows ?? 24)

        let rec = SessionRecorder(
            recordingId: recordingId,
            filePath: filePath,
            cols: cols,
            rows: rows,
            hostTitle: host.connectionString
        )
        recorder = rec
        rec.start()

        // 将录制元数据保存到数据库
        let recording = SessionRecording(
            id: recordingId,
            hostId: host.id,
            hostAlias: host.displayName,
            hostname: host.hostname,
            title: "",
            filePath: filePath,
            terminalCols: cols,
            terminalRows: rows
        )
        try? SessionRecordingRepository.shared.save(recording)
    }

    /// 停止录制当前会话
    /// - Returns: 更新后的录制记录（包含时长和文件大小），如果未在录制则返回 nil
    func stopRecording() -> SessionRecording? {
        guard let rec = recorder else { return nil }
        let stats = rec.stop()
        recorder = nil

        // 更新数据库中的录制元数据（补充时长和文件大小）
        let filePath = rec.filePath
        guard var recording = try? SessionRecordingRepository.shared.getAll().first(where: { $0.filePath == filePath }) else {
            return nil
        }
        recording.duration = stats.duration
        recording.fileSize = stats.fileSize
        try? SessionRecordingRepository.shared.save(recording)
        return recording
    }

    // MARK: - 私有方法

    /// 判断当前是否处于失败状态
    private var isFailedState: Bool {
        if case .failed = state {
            return true
        }
        return false
    }

    /// 是否需要继续检测认证/错误提示
    private var shouldDetectPrompts: Bool {
        switch state {
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return true
        default:
            return false
        }
    }

    /// 处理 SSH 进程的输出数据
    ///
    /// 这是数据流的核心处理方法，执行流程：
    /// 1. **转发到终端视图** — 直接调用 onOutput 回调，同步执行以确保低延迟
    /// 2. **录制输出** — 如正在录制则记录数据
    /// 3. **累计字节数** — 在 connecting 状态下累计接收字节数
    /// 4. **后台提示检测** — 在 promptQueue 上异步执行正则匹配
    ///    - 若检测到提示：重置字节计数，回到主线程处理提示
    ///    - 若未检测到且字节数超过阈值：判定连接成功，切换到 connected 状态
    ///
    /// - Parameter data: 从 PTY 接收到的原始数据
    private func handleOutput(_ data: Data) {
        // 转发到终端视图（低延迟关键路径）
        // 注意：已在 MainActor 上，此调用为同步执行
        onOutput?(data)

        // 录制输出数据
        recorder?.recordOutput(data)

        // 在 connecting 状态下累计接收字节数（用于判定连接成功）
        if state == .connecting {
            bytesReceivedSinceLastPrompt += data.count
        }

        // 在后台队列执行提示检测（将正则匹配从主线程移开）
        // 此优化可减少每个数据块约 0.5-2ms 的主线程阻塞
        if shouldDetectPrompts {
            promptQueue.async { [weak self] in
                guard let self = self else { return }
                if let promptType = self.promptDetector.feed(data) {
                    // 检测到提示 → 回到主线程处理
                    DispatchQueue.main.async {
                        self.bytesReceivedSinceLastPrompt = 0
                        self.handlePrompt(promptType)
                    }
                } else {
                    // 未检测到提示 → 检查是否已接收足够数据判定连接成功
                    DispatchQueue.main.async {
                        if self.state == .connecting,
                           self.bytesReceivedSinceLastPrompt >= Self.connectedThreshold {
                            self.state = .connected
                            self.onStateChange?(self.state)
                            self.connectionLog.markConnected()
                            // 连接成功后自动开始录制
                            self.startRecording()
                        }
                    }
                }
            }
        }
    }

    /// 处理检测到的 SSH 提示
    ///
    /// 根据提示类型执行相应的操作。各提示类型的处理优先级
    /// 由 PromptDetector.detect() 方法内部决定。
    ///
    /// **处理策略：**
    /// - 密码/口令提示：先查询 Keychain 自动填充，查无则弹出输入框
    /// - 主机密钥确认：更新状态等待用户确认
    /// - 错误类型提示：标记失败并更新状态
    ///
    /// - Parameter promptType: 检测到的提示类型
    private func handlePrompt(_ promptType: PromptDetector.PromptType) {
        switch promptType {
        case .password:
            connectionLog.addEntry(phase: .authenticating, message: String(localized: "Password authentication requested"))
            // 在后台异步查询 Keychain（避免 5-50ms 的 Keychain 查询阻塞主线程）
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                let savedPassword = KeychainManager.shared.getPassword(for: self.host)

                await MainActor.run {
                    if let password = savedPassword {
                        // Keychain 中存有密码 → 自动填充并继续
                        self.write(password + "\n")
                        self.promptDetector.clear()
                    } else {
                        // Keychain 中无密码 → 弹出密码输入框
                        self.state = .waitingForPassword
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .passphrase(let keyPath):
            connectionLog.addEntry(phase: .authenticating, message: String(localized: "Passphrase required for key"))
            // 在后台异步查询 Keychain 中保存的私钥口令
            Task.detached(priority: .userInitiated) { [weak self, keyPath] in
                guard let self = self else { return }
                var savedPassphrase: String?
                if let path = keyPath {
                    savedPassphrase = KeychainManager.shared.getPassphrase(forKeyPath: path)
                }

                await MainActor.run {
                    if let passphrase = savedPassphrase {
                        // Keychain 中存有口令 → 自动填充
                        self.write(passphrase + "\n")
                        self.promptDetector.clear()
                    } else {
                        // Keychain 中无口令 → 弹出口令输入框
                        self.state = .waitingForPassphrase(keyPath: keyPath)
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .hostKeyConfirm(let fingerprint):
            // 主机密钥确认 → 更新状态，等待用户在 UI 上确认
            connectionLog.addEntry(phase: .hostKeyVerification, message: String(localized: "Verifying host key..."))
            state = .waitingForHostKeyConfirm(fingerprint: fingerprint)
            onStateChange?(state)

        case .hostKeyChanged:
            // 主机密钥变更（安全警告）→ 标记失败并断开连接
            connectionLog.markFailed(message: String(localized: "Host key has changed"))
            state = .failed(.hostKeyChanged)
            onStateChange?(state)
            disconnect()

        case .unprotectedPrivateKey(let keyPath):
            // 私钥权限不安全 → 标记失败并断开连接
            connectionLog.markFailed(message: String(localized: "Private key has insecure permissions"))
            state = .failed(.unprotectedPrivateKey(keyPath: keyPath))
            onStateChange?(state)
            disconnect()

        case .connectionRefused:
            // 连接被拒绝 → 标记失败
            connectionLog.markFailed(message: String(localized: "Connection refused"))
            state = .failed(.connectionRefused)
            onStateChange?(state)

        case .connectionTimeout:
            // 连接超时 → 标记失败
            connectionLog.markFailed(message: String(localized: "Connection timed out"))
            state = .failed(.connectionTimeout)
            onStateChange?(state)

        case .authenticationFailed:
            // 认证失败 → 标记失败
            connectionLog.markFailed(message: String(localized: "Authentication failed"))
            state = .failed(.authenticationFailed)
            onStateChange?(state)
        }
    }

    /// 处理 SSH 子进程退出
    ///
    /// 根据退出原因和当前状态更新会话状态：
    /// - 正在断开时退出 → 正常断开（disconnected）
    /// - 退出码为 0 → 正常退出（disconnected）
    /// - 非零退出码 → 异常退出（failed），仅在当前非失败状态时设置
    ///
    /// - Parameter exitCode: 子进程退出码（0 表示正常，负值表示被信号终止）
    private func handleProcessExit(_ exitCode: Int32) {
        // 进程退出时停止自动录制
        if isRecording {
            _ = stopRecording()
            NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
        }

        if case .disconnecting = state {
            // 用户主动断开，属预期退出
            state = .disconnected
        } else if exitCode == 0 {
            // 正常退出（退出码为 0）
            state = .disconnected
        } else {
            // 异常退出（仅在当前非失败状态时标记，避免覆盖更具体的错误信息）
            if !isFailedState {
                state = .failed(.processExitedUnexpectedly(code: exitCode))
            }
        }
        onStateChange?(state)
        pty = nil
    }
}

// MARK: - 连接状态便捷查询

extension SSHSession {
    /// 是否已成功连接
    var isConnected: Bool {
        state == .connected
    }

    /// 是否正在连接过程中（包括等待密码、口令、主机密钥确认等中间状态）
    var isConnecting: Bool {
        switch state {
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return true
        default:
            return false
        }
    }
}
