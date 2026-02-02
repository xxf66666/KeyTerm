//
//  PromptDetector.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//
// ============================================================================
// SSH 提示检测器模块
//
// 本模块负责扫描 SSH 进程的输出文本，通过正则表达式和字符串匹配
// 识别各类交互提示和错误信息。
//
// 设计思路：
//   SSH 通过 PTY 与本应用通信，所有交互提示（密码输入、主机密钥确认等）
//   都以纯文本形式出现在输出流中。本检测器维护一个滚动缓冲区，
//   将每次收到的数据追加到缓冲区后进行匹配，以处理提示文本被拆分到
//   多个数据块中的情况。
//
// 检测优先级（从高到低）：
//   1. 主机密钥变更警告（最高优先级，安全问题）
//   2. 私钥文件权限不安全
//   3. 主机密钥确认提示
//   4. 密钥口令提示
//   5. 密码提示
//   6. 连接被拒绝
//   7. 连接超时
//   8. 认证失败
//
// 性能优化：
//   - 正则表达式在应用启动时编译一次（static let compiled），避免重复编译
//   - 错误检测使用纯字符串匹配（String.contains），比正则更快
//   - 缓冲区上限 2KB，超出时截断旧数据，防止内存无限增长
//
// 线程安全：
//   标记为 Sendable，缓冲区通过 NSLock 保护，可安全地从任意线程调用。
//   在实际使用中，feed() 在 SSHSession 的 promptQueue 后台队列上调用。
// ============================================================================

import Foundation

// MARK: - 提示检测器

/// SSH 输出提示检测器
///
/// 通过正则表达式和字符串匹配扫描 SSH 进程的输出，
/// 识别密码提示、密钥口令提示、主机密钥确认、连接错误等各类提示。
///
/// **关联组件：**
/// - `SSHSession`：上层调用方，在 promptQueue 上调用 `feed()` 方法
/// - `SSHSession.handlePrompt()`：接收检测结果并执行相应操作
///
/// **线程安全：** 标记为 Sendable，内部使用 NSLock 保护共享缓冲区
final class PromptDetector: Sendable {

    // MARK: - 提示类型枚举

    /// 可检测的提示类型
    ///
    /// 每种类型对应 SSH 连接过程中的一种交互场景或错误情况。
    enum PromptType: Equatable, Sendable {
        /// 密码提示（SSH 要求输入用户密码）
        case password
        /// 密钥口令提示（私钥文件被密码保护，需要输入口令解锁）
        /// - Parameter keyPath: 私钥文件路径（从提示文本中解析，可能为 nil）
        case passphrase(keyPath: String?)
        /// 主机密钥确认提示（首次连接未知主机，需要用户确认指纹）
        /// - Parameter fingerprint: 主机密钥指纹（从输出中提取，可能为 nil）
        case hostKeyConfirm(fingerprint: String?)
        /// 远程主机密钥已变更（严重安全警告，可能遭受中间人攻击）
        case hostKeyChanged
        /// 私钥文件权限不安全（如 chmod 644，SSH 拒绝使用权限过宽的私钥）
        /// - Parameter keyPath: 权限不安全的私钥文件路径
        case unprotectedPrivateKey(keyPath: String?)
        /// 连接被拒绝（远程端口未监听或被防火墙阻止）
        case connectionRefused
        /// 连接超时（网络不可达或远程主机无响应）
        case connectionTimeout
        /// 认证失败（密码错误、密钥不被接受等）
        case authenticationFailed
    }

    // MARK: - 预编译正则模式

    /// 预编译的正则表达式容器（应用启动时编译一次，线程安全的单例）
    ///
    /// 将正则编译从每次检测中移除，显著减少 CPU 开销。
    /// NSRegularExpression 本身是线程安全的。
    private struct CompiledPatterns: Sendable {
        /// 密码提示正则模式列表
        ///
        /// 匹配以下常见的 SSH 密码提示格式：
        /// - `Password:` / `password:` — 通用密码提示
        /// - `Password for user:` — 带用户名的密码提示
        /// - `(user@host) Password:` — 带括号前缀的密码提示
        /// - `user@host's password:` — OpenSSH 标准格式
        let passwordPatterns: [NSRegularExpression]

        /// 密钥口令提示正则模式列表
        ///
        /// 匹配格式：
        /// - `Enter passphrase for key '/path/to/key':` — 标准格式（带路径捕获组）
        /// - `Enter passphrase for /path/to/key:` — 简化格式
        let passphrasePatterns: [NSRegularExpression]

        /// 主机密钥确认提示正则模式列表
        ///
        /// 匹配格式：
        /// - `Are you sure you want to continue connecting (yes/no)?`
        /// - `Are you sure you want to continue connecting (yes/no/[fingerprint])?`
        /// - `Are you sure you want to continue connecting?` — 简短格式
        let hostKeyPatterns: [NSRegularExpression]

        /// 私钥权限不安全正则模式
        ///
        /// 匹配格式：`Permissions 0644 for '/path/to/key' are too open`
        /// 捕获组 1 为私钥文件路径
        let unprotectedKeyPattern: NSRegularExpression?

        /// 主机密钥指纹提取正则模式
        ///
        /// 匹配格式：`ED25519 key fingerprint is SHA256:xxxx`
        /// 支持 ED25519、RSA、ECDSA、DSA 算法
        /// 捕获组 1 为指纹字符串
        let fingerprintPattern: NSRegularExpression?

        init() {
            self.passwordPatterns = Self.compile([
                // 通用密码提示：Password: 或 password:
                "[Pp]assword\\s*:",
                // 带用户名的密码提示：Password for username:
                "[Pp]assword for .+:",
                // 带括号前缀：(user@host) Password:
                "\\(.+\\)\\s*[Pp]assword\\s*:",
                // OpenSSH 标准格式：user@host's password:
                ".+@.+'s password:"
            ])
            self.passphrasePatterns = Self.compile([
                // 标准口令提示（带路径捕获组）：Enter passphrase for key '/path':
                "Enter passphrase for (?:key )?['\"]?(.+?)['\"]?\\s*:",
                // 通用口令提示（无捕获组）
                "Enter passphrase for .+:"
            ])
            self.hostKeyPatterns = Self.compile([
                // 完整格式（含 yes/no 和可选 fingerprint 选项）
                "Are you sure you want to continue connecting \\(yes/no(?:/\\[fingerprint\\])?\\)\\?",
                // 简短格式
                "Are you sure you want to continue connecting\\?"
            ])
            self.unprotectedKeyPattern = try? NSRegularExpression(
                pattern: "Permissions [0-9]+ for ['\"]?(.+?)['\"]? are too open",
                options: []
            )
            self.fingerprintPattern = try? NSRegularExpression(
                pattern: "(?:ED25519|RSA|ECDSA|DSA) key fingerprint is ([A-Za-z0-9:+/=]+)",
                options: []
            )
        }

        /// 批量编译正则表达式（忽略编译失败的模式）
        private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
            patterns.compactMap { try? NSRegularExpression(pattern: $0, options: []) }
        }
    }

    /// 预编译的正则模式（静态单例，应用生命周期内只编译一次）
    private static let compiled = CompiledPatterns()

    // MARK: - 纯字符串匹配模式

    /// 主机密钥变更检测模式（纯字符串匹配，无需正则）
    ///
    /// SSH 检测到主机密钥变更时会输出包含大量 @ 符号的醒目警告横幅，
    /// 以及 "REMOTE HOST IDENTIFICATION HAS CHANGED" 警告文本。
    private static let hostKeyChangedPatterns: [String] = [
        // SSH 警告横幅的 @ 符号行
        "@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@",
        // 主机标识变更的核心警告文本
        "REMOTE HOST IDENTIFICATION HAS CHANGED",
        // 带 WARNING 前缀的变体
        "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED"
    ]

    /// 连接被拒绝的错误文本
    private static let connectionRefusedPattern = "Connection refused"

    /// 连接超时的错误文本
    private static let connectionTimeoutPattern = "Connection timed out"

    /// 认证失败的错误文本列表
    private static let authFailedPatterns = [
        // OpenSSH 密码认证失败时输出
        "Permission denied",
        // 通用认证失败提示
        "Authentication failed"
    ]

    // MARK: - 缓冲区状态

    /// 缓冲区互斥锁（保护 _buffer 的并发访问）
    private let bufferLock = NSLock()

    /// 内部缓冲区存储（受 bufferLock 保护）
    private var _buffer: String = ""

    /// 线程安全的缓冲区访问属性
    ///
    /// 所有对缓冲区的读写都通过此属性或直接在锁内操作。
    private var buffer: String {
        get {
            bufferLock.lock()
            defer { bufferLock.unlock() }
            return _buffer
        }
        set {
            bufferLock.lock()
            defer { bufferLock.unlock() }
            _buffer = newValue
        }
    }

    /// 缓冲区最大容量（2KB）
    ///
    /// 超过此大小时，截断前部保留后部（保留最新的数据）。
    /// 2KB 足以包含任何 SSH 提示的完整文本。
    private let maxBufferSize = 2048

    // MARK: - 公开方法

    /// 向检测器馈送二进制数据
    ///
    /// 将数据解码为 UTF-8 文本后调用文本版 feed 方法。
    /// - Parameter data: SSH 输出的原始数据
    /// - Returns: 检测到的提示类型，未检测到则返回 nil
    func feed(_ data: Data) -> PromptType? {
        guard let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return feed(text)
    }

    /// 向检测器馈送文本数据
    ///
    /// 执行流程：
    /// 1. 将文本追加到缓冲区
    /// 2. 如果缓冲区超过上限，截断保留尾部
    /// 3. 在当前缓冲区内容中执行提示检测
    ///
    /// - Parameter text: SSH 输出的文本
    /// - Returns: 检测到的提示类型，未检测到则返回 nil
    func feed(_ text: String) -> PromptType? {
        // 追加到缓冲区（在锁内操作以保证原子性）
        bufferLock.lock()
        _buffer += text
        // 缓冲区溢出时截断前部，保留最新数据
        if _buffer.count > maxBufferSize {
            _buffer = String(_buffer.suffix(maxBufferSize))
        }
        let currentBuffer = _buffer
        bufferLock.unlock()

        return detect(in: currentBuffer)
    }

    /// 清空缓冲区
    ///
    /// 在密码/口令发送后或状态转换时调用，
    /// 防止已处理的提示被重复检测。
    func clear() {
        buffer = ""
    }

    // MARK: - 私有检测方法

    /// 在文本中检测 SSH 提示
    ///
    /// 按优先级从高到低依次检测各类提示。一旦匹配成功立即返回，
    /// 不会继续检查低优先级的模式。
    ///
    /// **检测优先级说明：**
    /// 1. 主机密钥变更 — 最高优先级，因为这是安全问题，必须立即阻止
    /// 2. 私钥权限不安全 — 安全相关，需要立即报告
    /// 3. 主机密钥确认 — 需要在密码提示之前检测，避免误判
    /// 4. 密钥口令提示 — 需要在通用密码提示之前检测（"passphrase" 比 "password" 更具体）
    /// 5. 通用密码提示 — 最常见的认证提示
    /// 6. 错误类型 — 最低优先级，通常在连接/认证失败后出现
    ///
    /// - Parameter text: 要检测的文本（通常是完整的缓冲区内容）
    /// - Returns: 检测到的提示类型，未检测到则返回 nil
    private func detect(in text: String) -> PromptType? {
        // 优先级 1：检测主机密钥变更（安全问题，最高优先级）
        for pattern in Self.hostKeyChangedPatterns {
            if text.contains(pattern) {
                return .hostKeyChanged
            }
        }

        // 优先级 2：检测私钥文件权限不安全
        if text.contains("UNPROTECTED PRIVATE KEY FILE") {
            // 尝试通过正则提取具体的文件路径
            if let match = firstMatch(regex: Self.compiled.unprotectedKeyPattern, in: text),
               match.count > 1 {
                return .unprotectedPrivateKey(keyPath: match[1])
            }
            return .unprotectedPrivateKey(keyPath: nil)
        }

        // 优先级 3：检测主机密钥确认提示
        for regex in Self.compiled.hostKeyPatterns {
            if matches(regex: regex, in: text) {
                // 尝试从输出中提取主机密钥指纹
                let fingerprint = extractFingerprint(from: text)
                return .hostKeyConfirm(fingerprint: fingerprint)
            }
        }

        // 优先级 4：检测密钥口令提示（在密码提示之前，因为更具体）
        for regex in Self.compiled.passphrasePatterns {
            if let match = firstMatch(regex: regex, in: text) {
                // 尝试从捕获组提取密钥文件路径
                let keyPath = match.count > 1 ? match[1] : nil
                return .passphrase(keyPath: keyPath)
            }
        }

        // 优先级 5：检测通用密码提示
        for regex in Self.compiled.passwordPatterns {
            if matches(regex: regex, in: text) {
                return .password
            }
        }

        // 优先级 6：检测连接/认证错误
        if text.contains(Self.connectionRefusedPattern) {
            return .connectionRefused
        }

        if text.contains(Self.connectionTimeoutPattern) {
            return .connectionTimeout
        }

        for pattern in Self.authFailedPatterns {
            if text.contains(pattern) {
                return .authenticationFailed
            }
        }

        return nil
    }

    /// 使用预编译的正则表达式检查文本是否匹配
    /// - Parameters:
    ///   - regex: 预编译的正则表达式
    ///   - text: 要匹配的文本
    /// - Returns: 是否有匹配
    private func matches(regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    /// 使用预编译的正则表达式获取第一个匹配及其捕获组
    /// - Parameters:
    ///   - regex: 预编译的正则表达式（可为 nil，此时直接返回 nil）
    ///   - text: 要匹配的文本
    /// - Returns: 匹配结果数组（索引 0 为完整匹配，后续为捕获组），无匹配时返回 nil
    private func firstMatch(regex: NSRegularExpression?, in text: String) -> [String]? {
        guard let regex = regex else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else {
            return nil
        }

        // 提取所有匹配组（包括完整匹配和各捕获组）
        var results: [String] = []
        for i in 0..<match.numberOfRanges {
            if let range = Range(match.range(at: i), in: text) {
                results.append(String(text[range]))
            } else {
                results.append("")
            }
        }
        return results
    }

    /// 从 SSH 输出中提取主机密钥指纹
    ///
    /// 查找类似 "ED25519 key fingerprint is SHA256:xxxx" 的文本并提取指纹部分。
    /// - Parameter text: SSH 输出文本
    /// - Returns: 指纹字符串，未找到时返回 nil
    private func extractFingerprint(from text: String) -> String? {
        guard let match = firstMatch(regex: Self.compiled.fingerprintPattern, in: text),
              match.count > 1 else {
            return nil
        }
        return match[1]
    }
}
