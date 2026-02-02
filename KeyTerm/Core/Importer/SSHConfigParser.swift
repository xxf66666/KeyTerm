//
//  SSHConfigParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/2.
//

// ============================================================================
// SSH 配置文件解析器模块
// ============================================================================
// 本文件负责解析 OpenSSH 配置文件（~/.ssh/config）的内容，
// 将其转换为应用内可使用的结构化数据（SSHConfigEntry）。
//
// SSH 配置文件格式说明：
//   - 以 "Host" 指令开始一个主机配置块
//   - 后续行为该主机的配置选项（键值对，空格分隔）
//   - "#" 开头的行为注释
//   - 支持通配符（如 "web-*"），但本应用导入时会跳过
//   - IdentityFile 支持波浪号展开（~ → 用户主目录）
//   - 同一主机块中 IdentityFile 可出现多次
//
// 解析策略：
//   - 逐行扫描，遇到 Host 指令时保存上一个块、开始新块
//   - 使用累积器模式收集配置选项
//   - IdentityFile 特殊处理为数组（可多次出现）
//   - 其他未识别选项存入 extraOptions 字典
//
// 线程安全：本类标记为 Sendable，所有方法为静态方法，无共享状态
// ============================================================================

import Foundation

// MARK: - SSH 配置条目数据模型

/// 解析后的 SSH 配置主机条目
///
/// 对应 SSH 配置文件中一个 `Host` 块的所有配置信息。
/// 遵循 `Sendable` 以支持跨线程传递。
///
/// ## 示例配置块
/// ```
/// Host myserver
///     HostName 192.168.1.100
///     User admin
///     Port 2222
///     IdentityFile ~/.ssh/id_rsa
///     ProxyJump bastion
/// ```
struct SSHConfigEntry: Sendable {
    /// Host 指令的值，即主机别名（如 "myserver"、"web-*"）
    var host: String
    /// 实际主机名或 IP 地址（HostName 指令的值）
    var hostname: String?
    /// 登录用户名（User 指令的值）
    var user: String?
    /// 端口号（Port 指令的值）
    var port: Int?
    /// 私钥文件路径列表（IdentityFile 指令的值，可多个）
    /// 路径中的波浪号（~）已展开为用户主目录的绝对路径
    var identityFiles: [String]
    /// ProxyJump 跳板机配置
    var proxyJump: String?
    /// ProxyCommand 代理命令配置（ProxyJump 的替代方案）
    var proxyCommand: String?
    /// 其他未被特殊处理的 SSH 配置选项
    /// 键为选项名，值为选项值（均为字符串）
    var extraOptions: [String: String]

    /// 将解析后的配置条目转换为应用内的 Host 模型
    ///
    /// 转换规则：
    /// - alias: 使用 Host 别名
    /// - hostname: 使用 HostName 值，若无则回退到 Host 别名
    /// - port: 使用 Port 值，若无则默认 22
    /// - identityId: 设为 nil，由导入流程单独解析处理
    /// - extraOptions: 非空时序列化为 JSON 字符串
    ///
    /// - Returns: 转换后的 Host 实例
    func toHost() -> Host {
        var mergedOptions = extraOptions
        if let proxyCommand, !proxyCommand.isEmpty {
            mergedOptions["proxycommand"] = proxyCommand
        }
        return Host(
            alias: host,
            hostname: hostname ?? host,
            user: user,
            port: port ?? 22,
            groupId: nil,
            tags: [],
            notes: nil,
            isFavorite: false,
            proxyJump: proxyJump,
            identityId: nil, // 将在导入流程中由 SSHConfigImporter 单独解析
            extraOptions: mergedOptions.isEmpty ? nil : encodeExtraOptions(mergedOptions),
            createdAt: Date(),
            updatedAt: Date(),
            lastConnectedAt: nil,
            lastStatus: nil
        )
    }

    /// 将额外选项字典编码为 JSON 字符串
    ///
    /// 用于将 extraOptions 持久化到数据库的 Host 记录中。
    /// - Returns: JSON 格式的字符串，编码失败返回 nil
    private func encodeExtraOptions(_ options: [String: String]) -> String? {
        guard !options.isEmpty else { return nil }
        let jsonData = try? JSONSerialization.data(withJSONObject: options)
        return jsonData.flatMap { String(data: $0, encoding: .utf8) }
    }
}

// MARK: - 解析错误类型

/// SSH 配置文件解析错误
///
/// 定义了解析过程中可能出现的三类错误。
/// 遵循 `LocalizedError` 以提供用户友好的错误描述。
enum SSHConfigParseError: Error, LocalizedError {
    /// 配置文件不存在
    case fileNotFound
    /// 配置格式无效，附带行号和原因
    case invalidFormat(line: Int, reason: String)
    /// 文件读取失败，附带底层错误
    case readError(Error)

    /// 本地化的错误描述
    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "SSH config file not found"
        case .invalidFormat(let line, let reason):
            return "Invalid format at line \(line): \(reason)"
        case .readError(let error):
            return "Failed to read file: \(error.localizedDescription)"
        }
    }
}

// MARK: - SSH 配置文件解析器

/// SSH 配置文件解析器
///
/// 解析 OpenSSH 格式的配置文件（通常为 `~/.ssh/config`），
/// 将每个 `Host` 配置块转换为 `SSHConfigEntry` 结构。
///
/// ## 支持的配置指令
/// - `Host`: 主机别名（开始新的配置块）
/// - `HostName`: 实际主机名/IP
/// - `User`: 用户名
/// - `Port`: 端口号
/// - `IdentityFile`: 私钥文件路径（支持多个）
/// - `ProxyJump`: 跳板机配置
/// - `ProxyCommand`: 代理命令
/// - 其他指令存入 `extraOptions`
///
/// ## 线程安全
/// 标记为 `Sendable`，所有方法为静态方法，无实例状态。
final class SSHConfigParser: Sendable {

    // MARK: - 公开接口

    /// 解析指定路径的 SSH 配置文件
    /// - Parameter fileURL: SSH 配置文件的 URL
    /// - Returns: 解析后的主机配置条目数组
    /// - Throws: `SSHConfigParseError.fileNotFound` 文件不存在时抛出
    /// - Throws: `SSHConfigParseError.readError` 文件读取失败时抛出
    static func parse(fileURL: URL) throws -> [SSHConfigEntry] {
        // 检查文件是否存在
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw SSHConfigParseError.fileNotFound
        }

        // 以 UTF-8 编码读取文件内容
        let content: String
        do {
            content = try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            throw SSHConfigParseError.readError(error)
        }

        return try parse(content: content)
    }

    /// 解析 SSH 配置文件的文本内容
    ///
    /// 核心解析逻辑，按行扫描并构建配置块：
    /// 1. 跳过空行和注释行（# 开头）
    /// 2. 将每行解析为键值对
    /// 3. 遇到 Host 指令时，保存上一个配置块，开始新块
    /// 4. 非 Host 指令的键值对累积到当前块的选项中
    /// 5. 循环结束后保存最后一个配置块
    ///
    /// - Parameter content: 配置文件的文本内容
    /// - Returns: 解析后的主机配置条目数组
    /// - Throws: `SSHConfigParseError` 解析失败时抛出
    static func parse(content: String) throws -> [SSHConfigEntry] {
        var entries: [SSHConfigEntry] = []
        /// 当前正在解析的 Host 别名列表
        var currentHosts: [String]?
        /// 当前配置块累积的选项（IdentityFile 为字符串数组，其他为字符串）
        var currentOptions: [String: Any] = [:]
        /// 全局选项（在第一个 Host 之前定义）
        var globalOptions: [String: Any] = [:]
        /// 当前行号，用于错误报告
        var lineNumber = 0

        let lines = content.components(separatedBy: .newlines)

        for line in lines {
            lineNumber += 1

            // 跳过空行和注释行（以 # 开头的行）
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            // 将行解析为键值对（按首个空格分割）
            guard let (key, value) = parseLine(trimmed, lineNumber: lineNumber) else {
                // 无法解析的行（如只有关键字没有值）直接跳过
                continue
            }

            // Host 指令标志着一个新配置块的开始
            if key == "host" {
                // 保存上一个已完成的配置块
                if let hosts = currentHosts {
                    for host in hosts {
                        let entry = createEntry(host: host, options: currentOptions)
                        entries.append(entry)
                    }
                }

                // 开始新的配置块
                let hosts = value
                    .split(whereSeparator: { $0 == " " || $0 == "\t" })
                    .map { String($0) }
                currentHosts = hosts.isEmpty ? nil : hosts
                currentOptions = globalOptions
            } else {
                // 将非 Host 指令的选项累积到当前配置块中
                if currentHosts != nil {
                    accumulateOption(key: key, value: value, into: &currentOptions)
                } else {
                    accumulateOption(key: key, value: value, into: &globalOptions)
                }
                // 若 currentHost 为 nil，说明选项出现在第一个 Host 之前（全局选项），跳过
            }
        }

        // 处理最后一个配置块（循环结束时不会触发 Host 指令的保存逻辑）
        if let hosts = currentHosts {
            for host in hosts {
                let entry = createEntry(host: host, options: currentOptions)
                entries.append(entry)
            }
        }

        return entries
    }

    /// 解析默认位置（~/.ssh/config）的 SSH 配置文件
    /// - Returns: 解析后的主机配置条目数组
    /// - Throws: `SSHConfigParseError` 解析失败时抛出
    static func parseDefault() throws -> [SSHConfigEntry] {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let configURL = homeURL.appendingPathComponent(".ssh/config")
        return try parse(fileURL: configURL)
    }

    // MARK: - 私有辅助方法

    /// 将单行文本解析为键值对
    ///
    /// 按第一个空格分割，前半部分为键（如 "HostName"），后半部分为值。
    /// 只有关键字没有值的行返回 nil（对本应用无意义）。
    ///
    /// - Parameters:
    ///   - line: 去除首尾空格后的行文本
    ///   - lineNumber: 行号，用于错误报告（当前未使用但保留扩展性）
    /// - Returns: (键, 值) 元组，解析失败返回 nil
    private static func parseLine(_ line: String, lineNumber: Int) -> (String, String)? {
        // 按首个空白字符分割（空格或 Tab），保留值中可能的空格
        guard let splitIndex = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return nil
        }

        let key = String(line[..<splitIndex]).lowercased()
        let value = String(line[splitIndex...]).trimmingCharacters(in: .whitespaces)

        guard !key.isEmpty, !value.isEmpty else {
            return nil
        }

        return (key, value)
    }

    /// 将配置选项累积到选项字典中
    ///
    /// 特殊处理 `IdentityFile`：因为一个 Host 块中可能出现多个 IdentityFile 指令，
    /// 所以将其值累积为字符串数组。路径中的波浪号（~）会被展开为绝对路径。
    /// 其他选项只保留一个值（后出现的覆盖先出现的）。
    ///
    /// - Parameters:
    ///   - key: 配置指令名
    ///   - value: 配置值
    ///   - options: 累积选项的字典（inout 修改）
    private static func accumulateOption(key: String, value: String, into options: inout [String: Any]) {
        if key == "identityfile" {
            // IdentityFile 可出现多次，累积为数组
            var identities = options["identityfile"] as? [String] ?? []
            // 展开路径中的波浪号（~ → /Users/xxx）
            identities.append(expandPath(value))
            options["identityfile"] = identities
        } else {
            // 其他选项只保留最后一个值
            options[key] = value
        }
    }

    /// 从累积的选项字典创建 SSHConfigEntry 实例
    ///
    /// 遍历选项字典，将已知的配置指令映射到 SSHConfigEntry 的对应属性，
    /// 未识别的指令统一存入 extraOptions。
    ///
    /// - Parameters:
    ///   - host: Host 别名
    ///   - options: 累积的配置选项字典
    /// - Returns: 构建完成的 SSHConfigEntry 实例
    private static func createEntry(host: String, options: [String: Any]) -> SSHConfigEntry {
        var entry = SSHConfigEntry(
            host: host,
            hostname: nil,
            user: nil,
            port: nil,
            identityFiles: [],
            proxyJump: nil,
            proxyCommand: nil,
            extraOptions: [:]
        )

        for (key, value) in options {
            switch key {
            case "hostname":
                // 实际主机名/IP
                entry.hostname = value as? String

            case "user":
                // 登录用户名
                entry.user = value as? String

            case "port":
                // 端口号：从字符串转换为整数
                if let portStr = value as? String, let port = Int(portStr) {
                    entry.port = port
                }

            case "identityfile":
                // 私钥文件路径列表（已在累积阶段展开波浪号）
                if let files = value as? [String] {
                    entry.identityFiles = files
                }

            case "proxyjump":
                // 跳板机配置
                entry.proxyJump = value as? String

            case "proxycommand":
                // 代理命令配置
                entry.proxyCommand = value as? String

            default:
                // 未识别的选项统一存入 extraOptions
                if let strValue = value as? String {
                    entry.extraOptions[key] = strValue
                }
            }
        }

        return entry
    }

    /// 展开路径中的波浪号（~）为用户主目录绝对路径
    ///
    /// 处理规则：
    /// - 以 "~/" 开头的路径：将 "~" 替换为当前用户主目录路径
    ///   例如：~/.ssh/id_rsa → /Users/xxf/.ssh/id_rsa
    /// - 其他路径：原样返回（包括绝对路径和相对路径）
    ///
    /// 注意：不处理 "~username/" 格式（其他用户主目录），
    /// 因为 SSH 配置中通常只使用当前用户的主目录。
    ///
    /// - Parameter path: 可能包含波浪号的路径字符串
    /// - Returns: 展开后的路径字符串
    private static func expandPath(_ path: String) -> String {
        if path.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            return path.replacingOccurrences(of: "~", with: home)
        }
        return path
    }
}
