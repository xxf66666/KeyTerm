//
//  PTYController.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//
// ============================================================================
// PTY（伪终端）控制器模块
//
// 本模块封装了 UNIX 伪终端（Pseudo-Terminal）的创建和管理，用于与 SSH 子进程
// 进行双向通信。
//
// PTY 工作原理：
//   PTY 是一对虚拟的字符设备：master（主端）和 slave（从端）。
//   master 端由父进程（KeyTerm App）持有，slave 端由子进程（/usr/bin/ssh）持有。
//   写入 master 端的数据会出现在 slave 端（作为子进程的标准输入），
//   子进程写入 slave 端（标准输出/错误）的数据会出现在 master 端。
//
//   使用 forkpty() 系统调用一步完成 PTY 创建和进程 fork：
//   - 父进程：获得 master 文件描述符和子进程 PID
//   - 子进程：自动连接到 slave 端，stdin/stdout/stderr 均指向 PTY slave
//
// I/O 模型：
//   - 读取：使用 GCD DispatchSourceRead 监听 master FD 的可读事件
//   - 写入：通过专用 writeQueue 异步写入，避免阻塞主线程
//   - 进程监控：使用 DispatchSourceProcess 监听子进程退出事件
//
// UTF-8 边界处理：
//   由于网络数据到达 PTY 的时机不可控，一个 UTF-8 多字节字符可能被拆分到
//   两次 read() 调用中。本模块通过 splitUTF8Boundary() 方法在数据末尾
//   检测不完整的 UTF-8 序列，将其暂存到下次读取时拼接，确保输出给终端的
//   数据始终是有效的 UTF-8 文本。
//
// 线程安全：
//   标记为 @unchecked Sendable，内部通过 GCD 队列和原子操作保证线程安全。
//   - readSource 回调在全局并发队列执行
//   - writeQueue 是串行队列，保证写入顺序
//   - 回调通过 DispatchQueue.main.async 调度到主线程
// ============================================================================

import Foundation

// MARK: - PTY 控制器

/// 伪终端（PTY）控制器，管理 SSH 子进程的创建和 I/O 通信
///
/// 通过 Darwin 的 `forkpty()` 系统调用创建伪终端，并启动 SSH 进程作为子进程。
/// 提供异步的数据读写接口和进程生命周期管理。
///
/// **关联组件：**
/// - `SSHSession`：上层调用方，通过回调接收数据和进程退出通知
/// - `SSHCommandBuilder`：提供 SSH 命令路径和参数
///
/// **线程安全：** 标记为 `@unchecked Sendable`，通过 GCD 队列保证并发安全
final class PTYController: @unchecked Sendable {
    /// master 端文件描述符（-1 表示未初始化或已关闭）
    ///
    /// 父进程通过此 FD 与 SSH 子进程通信：
    /// - 读取此 FD 获取子进程的输出
    /// - 写入此 FD 发送数据到子进程的标准输入
    private var masterFD: Int32 = -1

    /// SSH 子进程的 PID（-1 表示无活跃子进程）
    private var childPID: pid_t = -1

    /// 读取事件的 GCD 调度源（监听 master FD 的可读事件）
    private var readSource: DispatchSourceRead?

    /// 进程监控的 GCD 调度源（监听子进程退出事件）
    private var processSource: DispatchSourceProcess?

    /// 专用写入队列（串行队列，将写操作从主线程移至后台执行）
    ///
    /// 使用 .userInteractive QoS 以确保用户键入的字符能快速发送到远程主机。
    private let writeQueue = DispatchQueue(label: "com.keyterm.pty.write", qos: .userInteractive)

    /// 数据接收回调（SSH 进程有输出时触发）
    ///
    /// 在主线程（DispatchQueue.main）上调用。
    var onDataReceived: ((Data) -> Void)?

    /// 进程退出回调（SSH 子进程退出时触发）
    ///
    /// 在主线程上调用，参数为进程退出码。
    var onProcessExit: ((Int32) -> Void)?

    /// 当前终端尺寸（列数 x 行数）
    private(set) var terminalSize: (cols: UInt16, rows: UInt16) = (80, 24)

    /// 上次读取遗留的不完整 UTF-8 字节
    ///
    /// 当 read() 读取到的数据末尾包含不完整的 UTF-8 多字节序列时，
    /// 将这些不完整字节暂存于此，在下次 read() 时与新数据拼接处理。
    private var pendingUTF8Bytes = Data()

    /// PTY 是否正在运行（子进程是否存活）
    var isRunning: Bool {
        childPID > 0
    }

    deinit {
        stop()
    }

    // MARK: - 公开方法

    /// 通过 forkpty 启动子进程
    ///
    /// 执行流程：
    /// 1. 设置初始终端窗口大小（winsize 结构体）
    /// 2. 调用 `forkpty()` 创建 PTY 并 fork 进程
    /// 3. 子进程中调用 `execve()` 执行 SSH 命令
    /// 4. 父进程中设置非阻塞模式，启动读取和进程监控
    ///
    /// - Parameters:
    ///   - path: 可执行文件路径（如 /usr/bin/ssh）
    ///   - arguments: 命令参数数组
    ///   - environment: 自定义环境变量（可选，会合并到继承的环境中）
    /// - Throws: `PTYError.forkFailed` 当 forkpty() 调用失败时
    func start(
        path: String,
        arguments: [String],
        environment: [String: String]? = nil
    ) throws {
        // 设置初始终端窗口大小（ws_xpixel/ws_ypixel 设为 0 表示不指定像素尺寸）
        var windowSize = winsize()
        windowSize.ws_col = terminalSize.cols
        windowSize.ws_row = terminalSize.rows
        windowSize.ws_xpixel = 0
        windowSize.ws_ypixel = 0

        // 调用 forkpty()：同时创建 PTY 并 fork 进程
        // 返回值：子进程中返回 0，父进程中返回子进程 PID，失败返回 -1
        // masterFD 参数：由系统填充 master 端文件描述符
        var masterFD: Int32 = -1
        let pid = forkpty(&masterFD, nil, nil, &windowSize)

        if pid < 0 {
            // forkpty() 失败（通常是系统资源不足）
            throw PTYError.forkFailed
        } else if pid == 0 {
            // ---- 子进程分支 ----
            // 此时 stdin/stdout/stderr 已自动连接到 PTY slave 端
            executeInChild(path: path, arguments: arguments, environment: environment)
            // 如果 execve 失败，以错误码 1 退出子进程
            _exit(1)
        } else {
            // ---- 父进程分支 ----
            self.masterFD = masterFD
            self.childPID = pid

            // 将 master FD 设为非阻塞模式，避免 read() 调用阻塞
            let flags = fcntl(masterFD, F_GETFL)
            _ = fcntl(masterFD, F_SETFL, flags | O_NONBLOCK)

            // 启动对 master FD 的异步读取
            startReading()

            // 启动子进程退出监控
            startProcessMonitor()
        }
    }

    /// 异步写入数据到 PTY
    ///
    /// 在专用的 writeQueue 上执行写操作，避免阻塞调用线程。
    /// 使用循环写入以处理部分写入的情况（write 系统调用可能不会一次写完所有数据）。
    ///
    /// - Parameter data: 要写入的数据（通常是用户键入的字符，UTF-8 编码）
    func write(_ data: Data) {
        guard masterFD >= 0 else { return }
        let fd = masterFD

        writeQueue.async {
            data.withUnsafeBytes { buffer in
                guard let baseAddress = buffer.baseAddress else { return }
                var remaining = buffer.count
                var offset = 0

                // 循环写入，处理部分写入的情况
                while remaining > 0 {
                    let written = Darwin.write(fd, baseAddress.advanced(by: offset), remaining)
                    if written < 0 {
                        if errno == EAGAIN || errno == EWOULDBLOCK {
                            // 非阻塞 FD 暂时无法写入，短暂等待后重试
                            usleep(100)
                            continue
                        }
                        // 实际写入错误（如 FD 已关闭），停止写入
                        break
                    }
                    offset += written
                    remaining -= written
                }
            }
        }
    }

    /// 异步写入字符串到 PTY
    /// - Parameter string: 要写入的字符串（将转换为 UTF-8 编码后写入）
    func write(_ string: String) {
        if let data = string.data(using: .utf8) {
            write(data)
        }
    }

    /// 设置终端窗口大小
    ///
    /// 通过 `ioctl(TIOCSWINSZ)` 系统调用通知 PTY slave 端终端尺寸已变更，
    /// SSH 进程会收到 SIGWINCH 信号，从而通知远程 shell 更新显示尺寸。
    ///
    /// - Parameters:
    ///   - cols: 终端列数（字符宽度）
    ///   - rows: 终端行数（字符高度）
    func setTerminalSize(cols: UInt16, rows: UInt16) {
        terminalSize = (cols, rows)
        guard masterFD >= 0 else { return }

        // 构造 winsize 结构体
        var size = winsize()
        size.ws_col = cols
        size.ws_row = rows
        size.ws_xpixel = 0
        size.ws_ypixel = 0

        // 通过 ioctl 发送终端尺寸变更通知
        _ = ioctl(masterFD, TIOCSWINSZ, &size)
    }

    /// 停止 PTY 并清理资源
    ///
    /// 执行流程：
    /// 1. 取消读取调度源
    /// 2. 取消进程监控调度源
    /// 3. 向子进程发送 SIGHUP 信号（挂断信号，通知其终端已关闭）
    /// 4. 调用 waitpid 回收子进程（使用 WNOHANG 避免阻塞）
    /// 5. 关闭 master 端文件描述符
    func stop() {
        // 停止读取（由 cancel handler 负责关闭 FD）
        let hadReadSource = readSource != nil
        readSource?.cancel()
        readSource = nil

        // 停止进程监控
        processSource?.cancel()
        processSource = nil

        // 终止子进程（发送 SIGHUP 信号模拟终端挂断）
        if childPID > 0 {
            kill(childPID, SIGHUP)
            // 使用 WNOHANG 非阻塞回收子进程，避免在主线程等待
            var status: Int32 = 0
            waitpid(childPID, &status, WNOHANG)
            childPID = -1
        }

        // 关闭 master 端文件描述符（仅在没有 readSource 的情况下）
        if !hadReadSource {
            closeMasterFD()
        }
    }

    // MARK: - 私有方法

    /// 在子进程中执行目标程序
    ///
    /// 此方法仅在 fork 后的子进程中调用。执行流程：
    /// 1. 构建环境变量（继承父进程环境并设置终端相关变量）
    /// 2. 将 Swift 字符串转换为 C 字符串数组（argv 和 envp）
    /// 3. 调用 `execve()` 替换当前进程映像为目标程序
    ///
    /// 注意：`execve()` 成功后不会返回（当前进程映像被替换）；
    /// 仅在失败时返回，随后由调用方执行 `_exit(1)`。
    ///
    /// - Parameters:
    ///   - path: 可执行文件路径
    ///   - arguments: 命令参数
    ///   - environment: 自定义环境变量
    private func executeInChild(
        path: String,
        arguments: [String],
        environment: [String: String]?
    ) {
        // 构建环境变量：继承父进程环境 + 设置终端相关变量
        var env = ProcessInfo.processInfo.environment
        // 设置终端类型为 xterm-256color（支持 256 色）
        env["TERM"] = "xterm-256color"
        // 设置 UTF-8 locale 以正确处理 CJK（中日韩）字符
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        env["LC_CTYPE"] = "en_US.UTF-8"
        // 启用 East Asian Ambiguous 字符宽字符处理
        env["NCURSES_NO_UTF8_ACS"] = "1"
        // 合并用户自定义环境变量
        if let customEnv = environment {
            for (key, value) in customEnv {
                env[key] = value
            }
        }

        // 将路径转换为 C 字符串
        let cPath = strdup(path)
        defer { free(cPath) }

        // 构建 argv 数组：第一个元素是程序路径，最后以 nil 结尾
        var argv: [UnsafeMutablePointer<CChar>?] = []
        argv.append(strdup(path))
        for arg in arguments {
            argv.append(strdup(arg))
        }
        argv.append(nil) // execve 要求 argv 以 NULL 结尾
        defer {
            for ptr in argv {
                free(ptr)
            }
        }

        // 构建 envp 数组：每个元素是 "KEY=VALUE" 格式的 C 字符串
        var envp: [UnsafeMutablePointer<CChar>?] = []
        for (key, value) in env {
            envp.append(strdup("\(key)=\(value)"))
        }
        envp.append(nil) // execve 要求 envp 以 NULL 结尾
        defer {
            for ptr in envp {
                free(ptr)
            }
        }

        // 调用 execve 替换进程映像（成功则不返回）
        execve(cPath, &argv, &envp)
    }

    /// 启动对 master FD 的异步读取
    ///
    /// 创建 GCD DispatchSourceRead 监听 master FD 的可读事件。
    /// 当 SSH 子进程有输出时，触发 readAvailableData() 读取数据。
    /// 回调在全局并发队列（userInteractive QoS）上执行以保证响应速度。
    private func startReading() {
        guard masterFD >= 0 else { return }

        let source = DispatchSource.makeReadSource(
            fileDescriptor: masterFD,
            queue: DispatchQueue.global(qos: .userInteractive)
        )

        // 有数据可读时触发
        source.setEventHandler { [weak self] in
            self?.readAvailableData()
        }

        // 调度源取消时关闭文件描述符
        source.setCancelHandler { [weak self] in
            self?.closeMasterFD()
        }

        source.resume()
        readSource = source
    }

    /// 启动子进程退出监控
    ///
    /// 创建 GCD DispatchSourceProcess 监听子进程的退出事件。
    /// 当 SSH 进程退出时，通过 waitpid 获取退出状态，
    /// 解析退出码后在主线程回调通知上层。
    private func startProcessMonitor() {
        guard childPID > 0 else { return }

        let source = DispatchSource.makeProcessSource(
            identifier: childPID,
            eventMask: .exit,
            queue: DispatchQueue.global(qos: .userInteractive)
        )

        source.setEventHandler { [weak self] in
            guard let self = self else { return }

            // 回收子进程，获取退出状态
            var status: Int32 = 0
            waitpid(self.childPID, &status, 0)

            // 解析退出码（重新实现 C 宏 WIFEXITED / WEXITSTATUS / WIFSIGNALED）
            // status 的低 7 位（0x7F）表示终止信号编号
            let exitCode: Int32
            let wstatus = status & 0x7F
            if wstatus == 0 {
                // WIFEXITED 为真：进程正常退出，退出码在 8-15 位
                exitCode = (status >> 8) & 0xFF
            } else if wstatus != 0x7F {
                // WIFSIGNALED 为真：进程被信号终止，返回负的信号编号
                exitCode = -wstatus
            } else {
                // 其他情况（如进程被停止），返回 -1
                exitCode = -1
            }

            // 在主线程通知上层
            DispatchQueue.main.async {
                self.onProcessExit?(exitCode)
            }
        }

        source.resume()
        processSource = source
    }

    /// 从 master FD 读取可用数据
    ///
    /// 执行流程：
    /// 1. 从 master FD 读取最多 8192 字节的数据
    /// 2. 将上次遗留的不完整 UTF-8 字节与本次数据拼接
    /// 3. 在 UTF-8 字符边界处分割数据，确保输出的数据是完整的 UTF-8 文本
    /// 4. 将完整数据通过回调发送到主线程
    /// 5. 将末尾不完整的 UTF-8 字节暂存，等待下次读取时拼接
    private func readAvailableData() {
        guard masterFD >= 0 else { return }

        // 使用 8KB 缓冲区读取数据
        var buffer = [UInt8](repeating: 0, count: 8192)
        let bytesRead = read(masterFD, &buffer, buffer.count)

        if bytesRead > 0 {
            // 将上次遗留的不完整 UTF-8 字节与本次数据拼接
            var data = pendingUTF8Bytes
            data.append(contentsOf: buffer[0..<bytesRead])
            pendingUTF8Bytes = Data()

            // 在 UTF-8 字符边界处分割，分离完整数据和不完整尾部
            let (completeData, incompleteBytes) = splitUTF8Boundary(data)
            pendingUTF8Bytes = incompleteBytes

            // 将完整的 UTF-8 数据发送到主线程
            if !completeData.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onDataReceived?(completeData)
                }
            }
        } else if bytesRead == 0 {
            // EOF：取消读取调度源，触发 FD 关闭
            readSource?.cancel()
        } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
            // 读取错误（非"暂时无数据"），取消读取调度源
            readSource?.cancel()
        }
    }

    /// 安全关闭 master FD（避免重复关闭）
    private func closeMasterFD() {
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }
    }

    // MARK: - UTF-8 边界处理

    /// 在有效的 UTF-8 字符边界处分割数据
    ///
    /// 防止将多字节 UTF-8 字符从中间截断（会导致终端显示乱码）。
    ///
    /// UTF-8 编码规则：
    /// - `0xxxxxxx`：单字节（ASCII，0x00-0x7F）
    /// - `110xxxxx 10xxxxxx`：双字节（拉丁扩展字符等）
    /// - `1110xxxx 10xxxxxx 10xxxxxx`：三字节（中文/日文/韩文等 CJK 字符）
    /// - `11110xxx 10xxxxxx 10xxxxxx 10xxxxxx`：四字节（emoji、罕见 CJK 字符等）
    /// - `10xxxxxx`：续接字节（continuation byte）
    ///
    /// 算法：从数据末尾向前扫描，统计续接字节数量，
    /// 根据引导字节（lead byte）判断序列是否完整。
    ///
    /// - Parameter data: 待分割的数据
    /// - Returns: 元组 (完整的 UTF-8 数据, 不完整的尾部字节)
    private func splitUTF8Boundary(_ data: Data) -> (Data, Data) {
        guard !data.isEmpty else { return (Data(), Data()) }

        let bytes = Array(data)
        var splitIndex = bytes.count

        // 从末尾向前扫描，查找可能不完整的 UTF-8 序列
        var i = bytes.count - 1
        var continuationCount = 0

        // 统计末尾的续接字节数量（10xxxxxx 格式）
        while i >= 0 && (bytes[i] & 0xC0) == 0x80 {
            continuationCount += 1
            i -= 1
        }

        if i >= 0 {
            let leadByte = bytes[i]

            // 根据引导字节高位确定预期的序列长度
            let expectedLength: Int
            if (leadByte & 0x80) == 0x00 {
                // 0xxxxxxx → ASCII 单字节，一定完整
                expectedLength = 1
            } else if (leadByte & 0xE0) == 0xC0 {
                // 110xxxxx → 双字节序列
                expectedLength = 2
            } else if (leadByte & 0xF0) == 0xE0 {
                // 1110xxxx → 三字节序列（中日韩字符最常见的编码）
                expectedLength = 3
            } else if (leadByte & 0xF8) == 0xF0 {
                // 11110xxx → 四字节序列（emoji、罕见 CJK 字符）
                expectedLength = 4
            } else {
                // 无效的引导字节，视为完整
                expectedLength = 1
            }

            // 实际长度 = 续接字节数 + 1（引导字节）
            let actualLength = continuationCount + 1

            if actualLength < expectedLength {
                // 序列不完整 → 在引导字节之前分割
                splitIndex = i
            }
        }

        // 返回分割结果
        if splitIndex == bytes.count {
            // 无不完整序列，全部数据有效
            return (data, Data())
        } else if splitIndex == 0 {
            // 全部数据都是不完整序列（罕见情况）
            return (Data(), data)
        } else {
            return (Data(bytes[0..<splitIndex]), Data(bytes[splitIndex...]))
        }
    }
}

// MARK: - PTY 错误类型

/// PTY 相关的错误枚举
enum PTYError: Error, LocalizedError {
    /// forkpty() 系统调用失败（通常是系统资源不足，如 PTY 数量达到上限）
    case forkFailed
    /// execve() 系统调用失败（通常是目标程序不存在或无执行权限）
    case execFailed

    /// 本地化的错误描述
    var errorDescription: String? {
        switch self {
        case .forkFailed:
            return "Failed to fork process with PTY"
        case .execFailed:
            return "Failed to execute command"
        }
    }
}
