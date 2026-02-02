//
//  SSHKeyParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//
// ============================================================================
// SSH 密钥解析器模块
//
// 本模块负责解析 SSH 私钥文件，提取密钥的元数据信息，
// 包括密钥类型、文件格式、是否加密等。
//
// 支持的密钥格式：
//   - OpenSSH 格式（"BEGIN OPENSSH PRIVATE KEY"）— 现代默认格式
//   - PEM PKCS#1 格式（"BEGIN RSA PRIVATE KEY"）— 传统 RSA 格式
//   - PEM SEC1 格式（"BEGIN EC PRIVATE KEY"）— 传统 EC 格式
//   - PEM DSA 格式（"BEGIN DSA PRIVATE KEY"）— 传统 DSA 格式
//   - PEM PKCS#8 格式（"BEGIN PRIVATE KEY"）— 通用格式
//   - PEM PKCS#8 加密格式（"BEGIN ENCRYPTED PRIVATE KEY"）
//
// 支持的密钥类型：
//   - RSA、Ed25519、ECDSA（P-256/P-384/P-521）、DSA
//   - 安全密钥变体：Ed25519-SK、ECDSA-SK
//
// 密钥类型检测策略：
//   - PEM 格式：通过文件头标识直接判断（如 "RSA PRIVATE KEY" → RSA）
//   - OpenSSH 格式：解码 base64 内容，在二进制数据中搜索密钥类型标识字符串
//
// 加密检测策略：
//   - PEM 格式：检查 "ENCRYPTED" 或 "Proc-Type: 4,ENCRYPTED" 标记
//   - OpenSSH 格式：解码后检查前 64 字节是否包含 "none"（无加密标记）
//
// 附加功能：
//   - 通过 ssh-keygen -y 导出公钥
//   - 通过 ssh-keygen -l 获取密钥指纹
//   - 读取密钥文件原始内容
//
// 注意：
//   所有文件访问均通过 BookmarkManager 的安全书签（Security-Scoped Bookmark）
//   进行，以支持 macOS 沙盒环境。
// ============================================================================

import Foundation

// MARK: - SSH 密钥信息

/// SSH 私钥文件的解析结果
///
/// 包含密钥的类型、格式、大小等元数据，用于在 UI 上展示密钥详情。
struct SSHKeyInfo: Sendable {
    /// 密钥算法类型（如 "RSA"、"Ed25519"、"ECDSA (P-256)"）
    let keyType: String
    /// 文件格式（如 "OpenSSH"、"PEM (PKCS#1)"、"PEM (PKCS#8 Encrypted)"）
    let format: String
    /// 文件大小（字节）
    let fileSize: Int64
    /// 文件最后修改日期
    let modificationDate: Date?
    /// 是否被密码（口令）加密保护
    let isEncrypted: Bool
}

// MARK: - SSH 密钥解析器

/// SSH 私钥文件解析器
///
/// 提供静态方法来解析 SSH 私钥文件并提取元数据。
/// 支持 OpenSSH、PEM 等多种格式的密钥文件。
///
/// **关联组件：**
/// - `BookmarkManager`：通过安全书签访问沙盒外的密钥文件
/// - `Identity`：身份认证模型，存储密钥的安全书签
/// - 密钥详情视图：展示解析后的密钥元数据
///
/// 所有方法为静态方法，无状态，可安全地在任意线程调用。
enum SSHKeyParser {

    // MARK: - 解析入口

    /// 通过安全书签解析密钥信息
    ///
    /// 使用 BookmarkManager 解析书签获取文件访问权限，
    /// 然后调用 parseFile(at:) 进行实际解析。
    ///
    /// - Parameter bookmark: 密钥文件的安全书签数据
    /// - Returns: 解析后的密钥信息，解析失败时返回 nil
    static func parse(bookmark: Data) -> SSHKeyInfo? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                parseFile(at: url)
            }
        } catch {
            return nil
        }
    }

    /// 通过文件 URL 解析密钥信息
    ///
    /// 读取文件内容，依次检测格式、类型、加密状态，并获取文件属性。
    /// 仅读取文件前 2048 字节用于头部分析，避免读取过大文件。
    ///
    /// - Parameter url: 密钥文件的 URL（调用方需确保已有访问权限）
    /// - Returns: 解析后的密钥信息，读取或解析失败时返回 nil
    static func parseFile(at url: URL) -> SSHKeyInfo? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }

        // 仅将前 2048 字节转换为字符串用于头部分析
        guard let header = String(data: data.prefix(2048), encoding: .utf8) else {
            return nil
        }

        // 依次检测格式、类型和加密状态
        let format = detectFormat(header)
        let keyType = detectKeyType(header, data: data)
        let isEncrypted = detectEncryption(header)

        // 获取文件属性（大小和修改日期）
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? Int64) ?? Int64(data.count)
        let modDate = attrs?[.modificationDate] as? Date

        return SSHKeyInfo(
            keyType: keyType,
            format: format,
            fileSize: fileSize,
            modificationDate: modDate,
            isEncrypted: isEncrypted
        )
    }

    // MARK: - 格式检测

    /// 检测密钥文件的格式
    ///
    /// 通过匹配文件头部的 PEM 标识行来判断格式类型。
    /// PEM 格式以 "-----BEGIN xxx-----" 开头，不同的 xxx 对应不同的格式。
    ///
    /// - Parameter header: 文件头部文本（前 2048 字节）
    /// - Returns: 格式名称字符串
    private static func detectFormat(_ header: String) -> String {
        if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            // 现代 OpenSSH 格式（ssh-keygen 默认生成）
            return "OpenSSH"
        } else if header.contains("BEGIN RSA PRIVATE KEY") {
            // 传统 PEM PKCS#1 格式（仅 RSA）
            return "PEM (PKCS#1)"
        } else if header.contains("BEGIN EC PRIVATE KEY") {
            // 传统 PEM SEC1 格式（仅椭圆曲线）
            return "PEM (SEC1)"
        } else if header.contains("BEGIN DSA PRIVATE KEY") {
            // 传统 PEM DSA 格式
            return "PEM (DSA)"
        } else if header.contains("BEGIN ENCRYPTED PRIVATE KEY") {
            // PEM PKCS#8 加密格式（算法无关的加密封装）
            return "PEM (PKCS#8 Encrypted)"
        } else if header.contains("BEGIN PRIVATE KEY") {
            // PEM PKCS#8 未加密格式（算法无关的通用封装）
            return "PEM (PKCS#8)"
        } else {
            return "Unknown"
        }
    }

    // MARK: - 密钥类型检测

    /// 检测密钥的算法类型
    ///
    /// PEM 格式可直接从头部标识判断类型；
    /// OpenSSH 格式需要解码 base64 内容，在二进制数据中搜索类型标识。
    ///
    /// - Parameters:
    ///   - header: 文件头部文本
    ///   - data: 文件完整二进制数据
    /// - Returns: 密钥类型名称（如 "RSA"、"Ed25519"）
    private static func detectKeyType(_ header: String, data: Data) -> String {
        // PEM 格式：从头部标识直接判断
        if header.contains("BEGIN RSA PRIVATE KEY") {
            return "RSA"
        } else if header.contains("BEGIN EC PRIVATE KEY") {
            return "ECDSA"
        } else if header.contains("BEGIN DSA PRIVATE KEY") {
            return "DSA"
        } else if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            // OpenSSH 格式：需要从二进制负载中解析密钥类型
            return parseOpenSSHKeyType(from: header) ?? "Unknown"
        } else {
            return "Unknown"
        }
    }

    /// 从 OpenSSH 格式的密钥中解析算法类型
    ///
    /// OpenSSH 私钥格式在 base64 编码的二进制负载中包含密钥类型标识字符串
    /// （如 "ssh-ed25519"、"ssh-rsa" 等）。本方法解码 base64 后在二进制数据中
    /// 搜索已知的密钥类型标识。
    ///
    /// 二进制负载结构（简化）：
    ///   magic ("openssh-key-v1\0") + cipher + kdf + kdfparams + numkeys + pubkey...
    ///   其中 pubkey 部分包含密钥类型字符串
    ///
    /// - Parameter content: 文件文本内容
    /// - Returns: 密钥类型名称，解析失败时返回 nil
    private static func parseOpenSSHKeyType(from content: String) -> String? {
        // 提取 base64 编码的正文（跳过 -----BEGIN/END----- 行和空行）
        let lines = content.components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }

        let base64String = lines.joined()
        guard let data = Data(base64Encoded: base64String) else {
            return nil
        }

        // 已知的密钥类型标识及其对应的显示名称
        let keyTypes: [(pattern: [UInt8], name: String)] = [
            (Array("ssh-ed25519".utf8), "Ed25519"),                    // Ed25519（最推荐的现代算法）
            (Array("ssh-rsa".utf8), "RSA"),                            // RSA（传统但广泛支持）
            (Array("ecdsa-sha2-nistp256".utf8), "ECDSA (P-256)"),      // ECDSA P-256 曲线
            (Array("ecdsa-sha2-nistp384".utf8), "ECDSA (P-384)"),      // ECDSA P-384 曲线
            (Array("ecdsa-sha2-nistp521".utf8), "ECDSA (P-521)"),      // ECDSA P-521 曲线
            (Array("ssh-dss".utf8), "DSA"),                            // DSA（已废弃，不推荐使用）
            (Array("sk-ssh-ed25519".utf8), "Ed25519-SK"),              // Ed25519 安全密钥变体（如 YubiKey）
            (Array("sk-ecdsa-sha2-nistp256".utf8), "ECDSA-SK"),        // ECDSA 安全密钥变体
        ]

        // 在解码后的二进制数据中搜索密钥类型标识
        let bytes = [UInt8](data)
        for (pattern, name) in keyTypes {
            if containsSubsequence(bytes, pattern) {
                return name
            }
        }

        return nil
    }

    // MARK: - 加密检测

    /// 检测密钥是否被加密（口令保护）
    ///
    /// 不同格式的加密检测策略：
    ///
    /// **PEM 格式：**
    /// - 检查 "ENCRYPTED" 关键字（PKCS#8 加密格式的头部标识）
    /// - 检查 "Proc-Type: 4,ENCRYPTED"（传统 PEM 加密标记，在头部和 base64 内容之间）
    ///
    /// **OpenSSH 格式：**
    /// - 未加密的 OpenSSH 密钥在二进制负载的 cipher 字段中使用 "none"
    /// - 加密的密钥使用 "aes256-ctr"、"aes256-cbc" 等加密算法名称
    /// - 通过检查前 64 字节是否包含 "none" 来快速判断
    ///
    /// - Parameter header: 文件头部文本
    /// - Returns: true 表示密钥已加密，false 表示未加密
    private static func detectEncryption(_ header: String) -> Bool {
        // PEM 格式加密检测
        if header.contains("ENCRYPTED") || header.contains("Proc-Type: 4,ENCRYPTED") {
            return true
        }
        // OpenSSH 格式加密检测
        if header.contains("BEGIN OPENSSH PRIVATE KEY") {
            // 解码 base64 内容并检查 cipher 字段
            let lines = header.components(separatedBy: .newlines)
                .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            let base64String = lines.joined()
            if let data = Data(base64Encoded: base64String) {
                let bytes = [UInt8](data)
                let nonePattern = Array("none".utf8)
                // 在前 64 字节中搜索 "none"：
                // OpenSSH 格式中 cipher 字段出现在 magic 字符串之后不远处
                // 如果找到 "none" 则说明未加密，否则说明使用了某种加密算法
                let searchRange = bytes.prefix(min(bytes.count, 64))
                if !containsSubsequence(Array(searchRange), nonePattern) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - 辅助方法

    /// 检查字节数组中是否包含指定的子序列
    ///
    /// 简单的滑动窗口搜索算法，在 array 中查找 sub 的首次出现。
    ///
    /// - Parameters:
    ///   - array: 要搜索的字节数组
    ///   - sub: 要查找的子序列
    /// - Returns: 是否找到子序列
    private static func containsSubsequence(_ array: [UInt8], _ sub: [UInt8]) -> Bool {
        guard sub.count <= array.count else { return false }
        for i in 0...(array.count - sub.count) {
            if Array(array[i..<(i + sub.count)]) == sub {
                return true
            }
        }
        return false
    }

    // MARK: - 密钥内容读取

    /// 读取私钥文件的原始文本内容
    ///
    /// 通过安全书签获取文件访问权限后读取完整的 PEM 文本。
    /// 用于在 UI 上展示密钥内容或进行复制操作。
    ///
    /// - Parameter bookmark: 密钥文件的安全书签数据
    /// - Returns: 密钥文件的 UTF-8 文本内容，读取失败时返回 nil
    static func readKeyContent(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                try String(contentsOf: url, encoding: .utf8)
            }
        } catch {
            return nil
        }
    }

    /// 通过 ssh-keygen 从私钥导出公钥
    ///
    /// 调用 `/usr/bin/ssh-keygen -y -f <私钥路径>` 命令导出对应的公钥。
    /// 如果密钥被加密（口令保护），由于标准输入被重定向到 /dev/null，
    /// ssh-keygen 无法获取口令，此时会返回 nil。
    ///
    /// - Parameter bookmark: 密钥文件的安全书签数据
    /// - Returns: 公钥字符串（如 "ssh-ed25519 AAAA..."），失败时返回 nil
    static func derivePublicKey(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
                // -y：从私钥导出公钥
                // -f：指定私钥文件路径
                process.arguments = ["-y", "-f", url.path]

                let outputPipe = Pipe()
                process.standardOutput = outputPipe
                // 丢弃错误输出（如加密密钥的口令提示）
                process.standardError = Pipe()
                // 将标准输入重定向到 /dev/null，防止 ssh-keygen 的口令提示阻塞进程
                process.standardInput = FileHandle.nullDevice

                try process.run()
                process.waitUntilExit()

                // 非零退出码表示失败（如密钥加密或文件无法读取）
                guard process.terminationStatus == 0 else { return nil }

                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (result?.isEmpty == true) ? nil : result
            }
        } catch {
            return nil
        }
    }

    /// 获取密钥的指纹信息
    ///
    /// 调用 `/usr/bin/ssh-keygen -l -f <密钥路径>` 获取密钥的指纹。
    /// 输出格式通常为：`<位数> <指纹哈希> <注释> (<算法>)`
    /// 例如：`256 SHA256:xxxxx user@host (ED25519)`
    ///
    /// - Parameter bookmark: 密钥文件的安全书签数据
    /// - Returns: 指纹信息字符串，失败时返回 nil
    static func fingerprint(bookmark: Data) -> String? {
        do {
            return try BookmarkManager.shared.withAccess(to: bookmark) { url in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
                // -l：显示密钥指纹
                // -f：指定密钥文件路径
                process.arguments = ["-l", "-f", url.path]

                let outputPipe = Pipe()
                process.standardOutput = outputPipe
                // 丢弃错误输出
                process.standardError = Pipe()
                // 将标准输入重定向到 /dev/null
                process.standardInput = FileHandle.nullDevice

                try process.run()
                process.waitUntilExit()

                guard process.terminationStatus == 0 else { return nil }

                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (result?.isEmpty == true) ? nil : result
            }
        } catch {
            return nil
        }
    }

    /// 将文件大小格式化为人类可读的字符串
    ///
    /// - Parameter bytes: 文件大小（字节）
    /// - Returns: 格式化的字符串（如 "1.5 KB"、"2.3 MB"）
    static func formatFileSize(_ bytes: Int64) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        } else if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
        }
    }
}
