//
//  SFTPController.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// SFTP 会话控制器模块
// ============================================================================
// 本文件实现了基于 PTY 的 SFTP 会话管理，通过系统 /usr/bin/sftp 命令与远程
// 服务器交互。核心职责包括：
//   1. SFTP 连接的生命周期管理（连接、认证、断开）
//   2. 命令队列的串行调度与结果回调
//   3. 文件浏览（ls、cd、pwd、mkdir、rm）
//   4. 文件传输（上传/下载），并记录传输历史
//   5. 与 Keychain 集成实现自动填充密码/密码短语
//
// 线程模型：
//   - 本类标记为 @MainActor，所有状态变更在主线程执行
//   - PTYController 在后台线程执行 I/O，通过回调调度到主线程
//   - Keychain 查询通过 Task.detached 在后台线程执行，避免阻塞 UI
//
// 状态机流转：
//   disconnected → connecting → [waitingForPassword/Passphrase/HostKey] → ready
//   ready → executing → ready（命令执行）
//   ready → transferring → ready（文件传输）
//   任意状态 → failed（错误发生时）
//   任意状态 → disconnected（断开连接或进程退出时）
// ============================================================================

import Foundation

// MARK: - SFTP 会话状态枚举

/// SFTP 会话状态机
///
/// 定义了 SFTP 会话从连接到断开的所有可能状态。
/// 遵循 `Equatable` 以便在 UI 层进行状态比较和条件渲染。
///
/// 状态流转图：
/// ```
/// disconnected → connecting → [waitingFor*] → ready ⇄ executing
///                                               ↓        ↑
///                                          transferring ──┘
///                                    任意状态 → failed
/// ```
enum SFTPState: Equatable {
    /// 未连接（初始状态或已断开）
    case disconnected
    /// 正在连接中（PTY 进程已启动，等待 sftp> 提示符）
    case connecting
    /// 等待用户输入密码（Keychain 中未找到已保存的密码）
    case waitingForPassword
    /// 等待用户输入密钥密码短语
    /// - Parameter keyPath: 触发提示的私钥文件路径，可能为 nil
    case waitingForPassphrase(keyPath: String?)
    /// 等待用户确认主机密钥指纹
    /// - Parameter fingerprint: 服务器返回的指纹字符串，可能为 nil
    case waitingForHostKeyConfirm(fingerprint: String?)
    /// 就绪，可以接受命令（已检测到 sftp> 提示符）
    case ready
    /// 正在执行命令（ls、cd、pwd 等非传输命令）
    case executing
    /// 正在进行文件传输（get/put 命令）
    case transferring
    /// 连接失败，附带错误描述信息
    case failed(String)
}

// MARK: - SFTP 会话控制器

/// SFTP 会话控制器，管理与远程服务器的 SFTP 交互
///
/// 通过 PTY 伪终端驱动系统 `/usr/bin/sftp` 进程，实现文件浏览和传输功能。
/// 采用命令队列机制保证 SFTP 命令串行执行，避免输出交错。
///
/// ## 关联组件
/// - `PTYController`: 底层伪终端管理，负责进程启动和 I/O
/// - `PromptDetector`: 检测认证提示（密码、密钥密码短语、主机密钥确认）
/// - `SFTPOutputParser`: 解析 sftp 命令输出为结构化数据
/// - `KeychainManager`: 查询已保存的凭据，实现自动填充
/// - `SFTPTransferRepository`: 持久化传输历史记录
///
/// ## 命令队列机制
/// 所有 SFTP 命令通过 `executeCommand(_:completion:)` 进入队列：
/// 1. 命令加入 `commandQueue` 队列尾部
/// 2. `processNextCommand()` 检查是否有命令正在执行
/// 3. 若空闲且状态就绪，取出队首命令发送给 PTY
/// 4. 设置 `isProcessingCommand = true` 防止并发执行
/// 5. 当检测到 `sftp>` 提示符时，标记当前命令完成
/// 6. 调用完成回调，并触发下一个命令的处理
///
/// ## 线程要求
/// 标记为 `@MainActor`，所有公开方法必须在主线程调用。
/// Keychain 查询通过 `Task.detached` 在后台执行以避免阻塞 UI。
@Observable
@MainActor
final class SFTPController: Identifiable {
    /// 控制器唯一标识符
    let id = UUID()
    /// 关联的主机配置信息
    let host: Host

    /// 当前会话状态（只读，内部修改）
    private(set) var state: SFTPState = .disconnected
    /// 当前远程工作目录路径
    private(set) var currentPath: String = "/"
    /// 当前目录下的文件/目录列表
    private(set) var entries: [SFTPFileEntry] = []
    /// 活跃的传输任务列表（进行中的上传/下载）
    private(set) var activeTransfers: [SFTPTransfer] = []

    /// 显示标题，取自主机的显示名称
    var title: String { host.displayName }

    // MARK: - 回调

    /// 状态变更回调，UI 层可监听此回调来响应状态变化
    var onStateChange: ((SFTPState) -> Void)?

    // MARK: - 私有属性

    /// PTY 伪终端控制器实例，管理 sftp 子进程
    private var pty: PTYController?
    /// 提示符检测器，用于识别认证相关的提示信息
    private let promptDetector = PromptDetector()
    /// 输出缓冲区，累积 sftp 进程的输出文本，直到检测到 sftp> 提示符
    private var outputBuffer = ""
    /// 输出缓冲区最大长度（超过则保留尾部，防止内存无限增长）
    private let outputBufferLimit = 65536
    /// 命令队列：存储待执行的 SFTP 命令及其完成回调
    /// 队列保证命令按 FIFO 顺序串行执行
    private var commandQueue: [(command: String, completion: ((String) -> Void)?, transferId: UUID?)] = []
    /// 当前正在执行的命令的完成回调
    private var currentCompletion: ((String) -> Void)?
    /// 标记是否有命令正在执行，防止并发发送命令到 sftp 进程
    private var isProcessingCommand = false
    /// 当前正在传输的任务 ID（用于进度更新）
    private var currentTransferId: UUID?

    /// 初始化 SFTP 控制器
    /// - Parameter host: 要连接的远程主机配置
    init(host: Host) {
        self.host = host
    }

    // MARK: - 连接管理

    /// 发起 SFTP 连接
    ///
    /// 执行流程：
    /// 1. 检查当前状态，只允许从 disconnected 或 failed 状态发起连接
    /// 2. 解析主机关联的 Identity（私钥身份），若有的话
    /// 3. 通过 `SSHCommandBuilder` 构建 sftp 命令参数
    /// 4. 创建 PTYController，启动 sftp 子进程
    /// 5. 注册输出回调和进程退出回调
    /// 6. 等待认证流程完成后进入 ready 状态
    func connect() {
        guard state == .disconnected || isFailedState else { return }

        state = .connecting
        onStateChange?(state)
        outputBuffer = ""

        // 解析关联的 Identity（SSH 私钥身份信息）
        var identity: Identity?
        if let identityId = host.identityId {
            identity = try? IdentityRepository.shared.get(id: identityId)
        }

        // 构建 sftp 命令行参数（包含端口、用户名、私钥路径等）
        let args = SSHCommandBuilder.buildSFTPArguments(for: host, identity: identity)

        // 创建并配置 PTY 控制器
        let pty = PTYController()
        self.pty = pty

        // 注册数据接收回调：sftp 进程有输出时触发
        pty.onDataReceived = { [weak self] data in
            self?.handleOutput(data)
        }

        // 注册进程退出回调：sftp 进程终止时触发
        pty.onProcessExit = { [weak self] exitCode in
            self?.handleProcessExit(exitCode)
        }

        // 启动 sftp 子进程
        do {
            try pty.start(path: Constants.SFTP.sftpPath, arguments: args)
        } catch {
            state = .failed(String(localized: "PTY error: \(error.localizedDescription)"))
            onStateChange?(state)
        }
    }

    /// 断开 SFTP 连接
    ///
    /// 向 sftp 进程发送 `bye` 命令优雅退出，然后停止 PTY 并清理资源。
    func disconnect() {
        guard state != .disconnected else { return }
        // 发送 bye 命令通知 sftp 进程退出
        pty?.write("bye\n")
        pty?.stop()
        pty = nil
        state = .disconnected
        onStateChange?(state)
    }

    // MARK: - SFTP 命令

    /// 列出目录内容
    ///
    /// 向 sftp 发送 `ls -la` 命令，解析输出并更新 `entries` 属性。
    /// - Parameter path: 目标目录路径，为 nil 时使用当前目录
    func listDirectory(_ path: String? = nil) {
        let targetPath = path ?? currentPath
        executeCommand("ls -la \(quotedPath(targetPath))") { [weak self] output in
            guard let self else { return }
            // 使用 SFTPOutputParser 将 ls -la 的文本输出解析为结构化的文件条目
            self.entries = SFTPOutputParser.parseDirectoryListing(output)
        }
    }

    /// 切换远程工作目录
    ///
    /// 执行流程：先发送 `cd` 命令切换目录，再发送 `pwd` 获取新路径，最后刷新目录列表。
    /// 三个命令通过嵌套回调保证执行顺序。
    /// - Parameter path: 目标目录路径
    func changeDirectory(_ path: String) {
        executeCommand("cd \(quotedPath(path))") { [weak self] _ in
            guard let self else { return }
            // cd 命令无有效输出，需要通过 pwd 获取切换后的实际路径
            self.executeCommand("pwd") { [weak self] output in
                guard let self else { return }
                if let newPath = SFTPOutputParser.parsePwd(output) {
                    self.currentPath = newPath
                }
                // 刷新新目录下的文件列表
                self.listDirectory()
            }
        }
    }

    /// 获取当前远程工作目录路径
    ///
    /// 发送 `pwd` 命令并解析输出，更新 `currentPath` 属性。
    func pwd() {
        executeCommand("pwd") { [weak self] output in
            guard let self else { return }
            if let path = SFTPOutputParser.parsePwd(output) {
                self.currentPath = path
            }
        }
    }

    /// 在远程服务器创建目录
    ///
    /// 创建成功后自动刷新当前目录列表。
    /// - Parameter name: 要创建的目录名称
    func mkdir(_ name: String) {
        executeCommand("mkdir \(quotedPath(name))") { [weak self] _ in
            self?.listDirectory()
        }
    }

    /// 删除远程文件或目录
    ///
    /// 根据 `isDirectory` 参数选择 `rmdir` 或 `rm` 命令。
    /// 删除成功后自动刷新当前目录列表。
    /// - Parameters:
    ///   - name: 要删除的文件或目录名称
    ///   - isDirectory: 是否为目录（决定使用 rmdir 还是 rm）
    func remove(_ name: String, isDirectory: Bool) {
        let cmd = isDirectory ? "rmdir \(quotedPath(name))" : "rm \(quotedPath(name))"
        executeCommand(cmd) { [weak self] _ in
            self?.listDirectory()
        }
    }

    /// 从远程服务器下载文件或目录
    ///
    /// 执行流程：
    /// 1. 创建 `SFTPTransfer` 记录并持久化到数据库
    /// 2. 切换到 `transferring` 状态
    /// 3. 发送 `get` 命令（目录加 `-r` 递归参数）
    /// 4. 根据输出判断成功/失败，更新传输记录状态
    ///
    /// - Parameters:
    ///   - remotePath: 远程文件/目录路径
    ///   - localPath: 本地保存路径
    ///   - isDirectory: 是否为目录（决定是否使用 `-r` 递归下载）
    func download(remotePath: String, localPath: String, isDirectory: Bool = false) {
        let fileName = (remotePath as NSString).lastPathComponent
        let fileSize: Int64
        if !isDirectory, let entry = entries.first(where: { $0.name == fileName }) {
            fileSize = entry.size
        } else {
            fileSize = 0
        }
        // 创建传输记录
        let transfer = SFTPTransfer(
            hostId: host.id,
            hostAlias: host.displayName,
            direction: .download,
            localPath: localPath,
            remotePath: remotePath,
            fileName: fileName,
            fileSize: fileSize,
            status: .inProgress
        )
        activeTransfers.append(transfer)
        try? SFTPTransferRepository.shared.save(transfer)

        // 切换到传输状态
        state = .transferring
        onStateChange?(state)

        // 构建 get 命令：目录需要 -r 参数进行递归下载
        let cmd = isDirectory
            ? "get -r \(quotedPath(remotePath)) \(quotedPath(localPath))"
            : "get \(quotedPath(remotePath)) \(quotedPath(localPath))"
        executeCommand(cmd, transferId: transfer.id) { [weak self] output in
            guard let self else { return }
            // 传输完成，恢复 ready 状态
            self.state = .ready
            self.onStateChange?(self.state)
            self.currentTransferId = nil

            // 检测输出中是否包含错误信息
            if let error = SFTPOutputParser.detectError(output) {
                // 传输失败：更新本地记录和数据库
                var failed = transfer
                failed.status = .failed
                failed.errorMessage = error
                try? SFTPTransferRepository.shared.markFailed(transfer, error: error)
                self.updateActiveTransfer(failed)
            } else {
                // 传输成功：标记完成
                var completed = transfer
                completed.status = .completed
                completed.bytesTransferred = completed.fileSize
                try? SFTPTransferRepository.shared.markCompleted(transfer)
                self.updateActiveTransfer(completed)
            }
        }
    }

    /// 上传本地文件或目录到远程服务器
    ///
    /// 执行流程与 `download` 类似，使用 `put` 命令。
    /// 上传成功后会额外刷新当前目录列表以显示新文件。
    ///
    /// - Parameters:
    ///   - localPath: 本地文件/目录路径
    ///   - remotePath: 远程目标路径
    ///   - isDirectory: 是否为目录（决定是否使用 `-r` 递归上传）
    func upload(localPath: String, remotePath: String, isDirectory: Bool = false) {
        let fileName = (localPath as NSString).lastPathComponent
        let fileSize = isDirectory ? 0 : (fileSizeOnDisk(localPath) ?? 0)
        // 创建传输记录
        let transfer = SFTPTransfer(
            hostId: host.id,
            hostAlias: host.displayName,
            direction: .upload,
            localPath: localPath,
            remotePath: remotePath,
            fileName: fileName,
            fileSize: fileSize,
            status: .inProgress
        )
        activeTransfers.append(transfer)
        try? SFTPTransferRepository.shared.save(transfer)

        // 切换到传输状态
        state = .transferring
        onStateChange?(state)

        // 构建 put 命令：目录需要 -r 参数进行递归上传
        let cmd = isDirectory
            ? "put -r \(quotedPath(localPath)) \(quotedPath(remotePath))"
            : "put \(quotedPath(localPath)) \(quotedPath(remotePath))"
        executeCommand(cmd, transferId: transfer.id) { [weak self] output in
            guard let self else { return }
            // 传输完成，恢复 ready 状态
            self.state = .ready
            self.onStateChange?(self.state)
            self.currentTransferId = nil

            // 检测输出中是否包含错误信息
            if let error = SFTPOutputParser.detectError(output) {
                // 传输失败：更新记录
                var failed = transfer
                failed.status = .failed
                failed.errorMessage = error
                try? SFTPTransferRepository.shared.markFailed(transfer, error: error)
                self.updateActiveTransfer(failed)
            } else {
                // 传输成功：标记完成并刷新目录列表
                var completed = transfer
                completed.status = .completed
                completed.bytesTransferred = completed.fileSize
                try? SFTPTransferRepository.shared.markCompleted(transfer)
                self.updateActiveTransfer(completed)
                // 上传成功后刷新目录，让用户看到新文件
                self.listDirectory()
            }
        }
    }

    // MARK: - 认证响应

    /// 发送密码进行认证
    ///
    /// 当 Keychain 中未找到已保存的密码时，UI 层弹出密码输入框，
    /// 用户输入后调用此方法将密码发送给 sftp 进程。
    /// - Parameter password: 用户输入的密码
    func sendPassword(_ password: String) {
        guard state == .waitingForPassword else { return }
        // 将密码写入 PTY，sftp 进程会读取并完成认证
        pty?.write(password + "\n")
        state = .connecting
        onStateChange?(state)
        // 清空提示检测器缓冲区，准备检测下一个提示
        promptDetector.clear()
    }

    /// 发送密钥密码短语进行认证
    ///
    /// 当 Keychain 中未找到已保存的密码短语时，UI 层弹出输入框，
    /// 用户输入后调用此方法将密码短语发送给 sftp 进程。
    /// - Parameters:
    ///   - passphrase: 用户输入的密码短语
    ///   - forKeyPath: 关联的私钥文件路径
    func sendPassphrase(_ passphrase: String, forKeyPath keyPath: String?) {
        guard case .waitingForPassphrase = state else { return }
        pty?.write(passphrase + "\n")
        state = .connecting
        onStateChange?(state)
        promptDetector.clear()
    }

    /// 响应主机密钥确认
    ///
    /// 当首次连接到未知主机时，sftp 会提示确认主机密钥指纹。
    /// 用户选择接受或拒绝后调用此方法。
    /// - Parameter accept: true 接受并继续连接，false 拒绝并断开
    func sendHostKeyResponse(accept: Bool) {
        guard case .waitingForHostKeyConfirm = state else { return }
        pty?.write(accept ? "yes\n" : "no\n")
        if accept {
            state = .connecting
        } else {
            // 用户拒绝，断开连接
            disconnect()
        }
        onStateChange?(state)
        promptDetector.clear()
    }

    // MARK: - 私有辅助方法

    /// 判断当前是否处于 failed 状态
    private var isFailedState: Bool {
        if case .failed = state { return true }
        return false
    }

    /// 将命令加入执行队列
    ///
    /// 命令队列机制的入口。所有 SFTP 命令都通过此方法进入队列，
    /// 保证命令按顺序串行执行，避免并发发送导致输出交错。
    /// - Parameters:
    ///   - command: 要执行的 SFTP 命令字符串
    ///   - completion: 命令完成后的回调，参数为命令的完整输出文本
    private func executeCommand(
        _ command: String,
        transferId: UUID? = nil,
        completion: ((String) -> Void)? = nil
    ) {
        commandQueue.append((command: command, completion: completion, transferId: transferId))
        processNextCommand()
    }

    /// 处理队列中的下一个命令
    ///
    /// 命令调度核心逻辑：
    /// 1. 检查前置条件：没有命令在执行、队列非空、状态允许执行
    /// 2. 从队列头部取出命令
    /// 3. 清空输出缓冲区，准备收集新命令的输出
    /// 4. 如果当前是 ready 状态，切换到 executing 状态
    /// 5. 将命令文本写入 PTY 发送给 sftp 进程
    private func processNextCommand() {
        // 前置条件：无命令执行中 + 队列非空 + 状态为 ready 或 transferring
        guard !isProcessingCommand, !commandQueue.isEmpty, state == .ready || state == .transferring else { return }

        isProcessingCommand = true
        let next = commandQueue.removeFirst()
        currentCompletion = next.completion
        currentTransferId = next.transferId
        // 清空输出缓冲区，开始收集新命令的输出
        outputBuffer = ""

        // 仅在 ready 状态下切换到 executing（transferring 状态保持不变）
        if state == .ready {
            state = .executing
            onStateChange?(state)
        }

        // 将命令发送给 sftp 进程
        pty?.write(next.command + "\n")
    }

    /// 处理 sftp 进程的输出数据
    ///
    /// 这是整个控制器的核心数据处理方法，根据当前状态采取不同策略：
    ///
    /// **连接阶段**（connecting/waitingFor*）：
    /// - 通过 PromptDetector 检测认证提示（密码、密码短语、主机密钥）
    /// - 检测 sftp> 提示符，表示连接成功
    /// - 连接成功后自动执行 pwd + ls 获取初始目录信息
    ///
    /// **命令执行阶段**（executing/transferring）：
    /// - 累积输出到 outputBuffer
    /// - 当检测到 sftp> 提示符时，表示命令执行完成
    /// - 调用当前命令的完成回调，并触发下一个命令
    ///
    /// - Parameter data: 从 PTY 读取的原始数据
    private func handleOutput(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        outputBuffer += text
        if outputBuffer.count > outputBufferLimit {
            outputBuffer = String(outputBuffer.suffix(outputBufferLimit))
        }

        if state == .transferring {
            updateTransferProgress(from: text)
        }

        // 连接阶段：检测认证提示和连接成功标志
        if isWaitingForAuth {
            // 尝试通过 PromptDetector 识别认证提示
            if let promptType = promptDetector.feed(data) {
                handlePrompt(promptType)
                return
            }

            // 检测 sftp> 提示符，表示认证通过、连接建立成功
            if SFTPOutputParser.isPrompt(outputBuffer) {
                state = .ready
                onStateChange?(state)
                outputBuffer = ""
                promptDetector.clear()

                // 连接成功后自动获取当前目录和文件列表
                // 先执行 pwd 获取路径，再在回调中执行 ls
                executeCommand("pwd") { [weak self] output in
                    guard let self else { return }
                    if let path = SFTPOutputParser.parsePwd(output) {
                        self.currentPath = path
                    }
                    self.listDirectory()
                }
                return
            }
        }

        // 命令执行阶段：检测命令完成标志（sftp> 提示符）
        if state == .executing || state == .transferring {
            // 检查最新输出或完整缓冲区中是否包含 sftp> 提示符
            if SFTPOutputParser.isPrompt(text) || SFTPOutputParser.isPrompt(outputBuffer) {
                // 命令执行完成，保存结果并重置状态
                let result = outputBuffer
                let completion = currentCompletion
                currentCompletion = nil
                outputBuffer = ""
                isProcessingCommand = false

                // 仅在 executing 状态下恢复为 ready（transferring 由调用方管理）
                if state == .executing {
                    state = .ready
                    onStateChange?(state)
                }

                // 调用完成回调，传递命令的完整输出
                completion?(result)
                // 触发队列中下一个命令的处理
                processNextCommand()
            }
        }
    }

    /// 判断当前是否处于等待认证的阶段
    ///
    /// 在这些状态下，输出数据需要经过 PromptDetector 检测认证提示。
    private var isWaitingForAuth: Bool {
        switch state {
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return true
        default:
            return false
        }
    }

    /// 处理检测到的认证提示
    ///
    /// 根据提示类型执行不同的处理逻辑：
    /// - **密码提示**：先查 Keychain，找到则自动填充，否则弹出输入框
    /// - **密码短语提示**：同上，根据私钥路径查询 Keychain
    /// - **主机密钥确认**：切换状态，等待用户确认
    /// - **主机密钥变更**：视为安全威胁，直接断开连接
    /// - **连接错误**：设置失败状态并通知 UI
    ///
    /// - Parameter promptType: PromptDetector 检测到的提示类型
    private func handlePrompt(_ promptType: PromptDetector.PromptType) {
        switch promptType {
        case .password:
            // 尝试从 Keychain 自动填充密码
            // 使用 Task.detached 在后台线程查询 Keychain，避免阻塞主线程
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                // Keychain 查询 key 格式为 "user@hostname:port"
                let savedPassword = KeychainManager.shared.getPassword(for: self.host)
                await MainActor.run {
                    if let password = savedPassword {
                        // Keychain 中找到密码，自动发送并继续连接
                        self.pty?.write(password + "\n")
                        self.promptDetector.clear()
                    } else {
                        // 未找到已保存的密码，切换状态触发 UI 弹出密码输入框
                        self.state = .waitingForPassword
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .passphrase(let keyPath):
            // 尝试从 Keychain 自动填充密钥密码短语
            Task.detached(priority: .userInitiated) { [weak self, keyPath] in
                guard let self = self else { return }
                var savedPassphrase: String?
                if let path = keyPath {
                    // Keychain 查询 key 格式为 "key:/path/to/key"
                    savedPassphrase = KeychainManager.shared.getPassphrase(forKeyPath: path)
                }
                await MainActor.run {
                    if let passphrase = savedPassphrase {
                        // 找到密码短语，自动发送
                        self.pty?.write(passphrase + "\n")
                        self.promptDetector.clear()
                    } else {
                        // 未找到，切换状态触发 UI 弹出输入框
                        self.state = .waitingForPassphrase(keyPath: keyPath)
                        self.onStateChange?(self.state)
                    }
                }
            }

        case .hostKeyConfirm(let fingerprint):
            // 首次连接到未知主机，等待用户确认指纹
            state = .waitingForHostKeyConfirm(fingerprint: fingerprint)
            onStateChange?(state)

        case .hostKeyChanged:
            // 主机密钥已变更（可能的中间人攻击），直接断开
            state = .failed(String(localized: "Host key has changed"))
            onStateChange?(state)
            disconnect()

        case .connectionRefused:
            // 连接被远程主机拒绝
            state = .failed(String(localized: "Connection refused"))
            onStateChange?(state)

        case .connectionTimeout:
            // 连接超时
            state = .failed(String(localized: "Connection timed out"))
            onStateChange?(state)

        case .authenticationFailed:
            // 认证失败（密码或密钥不正确）
            state = .failed(String(localized: "Authentication failed"))
            onStateChange?(state)

        default:
            break
        }
    }

    /// 处理 sftp 子进程退出
    ///
    /// 无论退出码是什么，都将状态设为 disconnected 并清理 PTY 引用。
    /// - Parameter exitCode: 进程退出码
    private func handleProcessExit(_ exitCode: Int32) {
        if state != .disconnected {
            state = .disconnected
            onStateChange?(state)
        }
        pty = nil
    }

    /// 解析并更新传输进度
    private func updateTransferProgress(from text: String) {
        guard let transferId = currentTransferId,
              let index = activeTransfers.firstIndex(where: { $0.id == transferId }) else {
            return
        }

        let normalized = text.replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: .newlines)
        for line in lines {
            guard let progress = SFTPOutputParser.parseTransferProgress(line) else { continue }
            applyTransferProgress(progress, transferIndex: index)
        }
    }

    /// 将解析到的进度应用到当前传输记录
    private func applyTransferProgress(_ progress: SFTPOutputParser.TransferProgress, transferIndex: Int) {
        var transfer = activeTransfers[transferIndex]
        let originalFileSize = transfer.fileSize

        let progressName = (progress.fileName as NSString).lastPathComponent
        if !progressName.isEmpty, progressName != transfer.fileName {
            return
        }

        guard let transferredBytes = parseByteCount(progress.transferred) else { return }

        var fileSize = transfer.fileSize
        if fileSize == 0, progress.percent > 0 {
            let estimated = Int64((Double(transferredBytes) / Double(progress.percent)) * 100.0)
            fileSize = max(estimated, transferredBytes)
        }

        var bytesTransferred = transferredBytes
        if fileSize > 0 {
            let percentBytes = Int64((Double(fileSize) * Double(progress.percent)) / 100.0)
            bytesTransferred = min(fileSize, max(transferredBytes, percentBytes))
        }

        if transfer.bytesTransferred == bytesTransferred && transfer.fileSize == fileSize {
            return
        }

        transfer.fileSize = fileSize
        transfer.bytesTransferred = bytesTransferred
        transfer.status = .inProgress
        updateActiveTransfer(transfer)

        if transfer.fileSize > 0 && originalFileSize == 0 {
            try? SFTPTransferRepository.shared.save(transfer)
        } else {
            try? SFTPTransferRepository.shared.updateProgress(transfer, bytesTransferred: bytesTransferred)
        }
    }

    /// 更新活跃传输列表中的指定传输记录
    ///
    /// 通过 ID 匹配找到对应记录并替换，用于更新传输状态（成功/失败）。
    /// - Parameter transfer: 更新后的传输记录
    private func updateActiveTransfer(_ transfer: SFTPTransfer) {
        if let index = activeTransfers.firstIndex(where: { $0.id == transfer.id }) {
            activeTransfers[index] = transfer
        }
    }

    /// 解析类似 "123KB" / "1.2MB" 的容量字符串为字节数
    private func parseByteCount(_ text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let numberPart = trimmed.prefix { $0.isNumber || $0 == "." }
        let unitPart = trimmed.suffix(from: numberPart.endIndex).trimmingCharacters(in: .whitespacesAndNewlines)

        guard let value = Double(numberPart) else { return nil }
        let unit = unitPart.uppercased()

        let multiplier: Double
        switch unit {
        case "", "B":
            multiplier = 1
        case "K", "KB":
            multiplier = 1024
        case "M", "MB":
            multiplier = 1024 * 1024
        case "G", "GB":
            multiplier = 1024 * 1024 * 1024
        case "T", "TB":
            multiplier = 1024 * 1024 * 1024 * 1024
        default:
            return nil
        }

        return Int64(value * multiplier)
    }

    /// 获取本地文件大小（字节）
    private func fileSizeOnDisk(_ path: String) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }
        return size.int64Value
    }

    /// 安全拼接路径组件，避免产生双斜杠
    ///
    /// 特殊处理根路径 `/`，避免生成 `//name` 的格式。
    /// - Parameters:
    ///   - base: 基础路径
    ///   - name: 要追加的文件/目录名
    /// - Returns: 拼接后的完整路径
    func joinPath(_ base: String, _ name: String) -> String {
        if base == "/" { return "/\(name)" }
        return "\(base)/\(name)"
    }

    /// 生成可安全用于 sftp 命令的路径参数
    private func quotedPath(_ path: String) -> String {
        let cleaned = path
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\0", with: "")
        let escaped = cleaned
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
