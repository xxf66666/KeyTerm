//
//  SFTPOutputParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// SFTP 输出解析器模块
// ============================================================================
// 本文件负责将 sftp 进程的文本输出解析为结构化数据。
// sftp 命令行工具的输出是纯文本格式，本解析器通过字符串匹配和正则表达式
// 将其转换为应用内可使用的数据结构。
//
// 解析策略概览：
//   - 提示符检测：检查最后一个非空行是否为 "sftp>"
//   - 目录列表解析：逐行解析 `ls -la` 输出，按空格分割并提取各字段
//   - pwd 解析：匹配 "Remote working directory:" 前缀或纯路径行
//   - 传输进度解析：使用正则表达式匹配百分比、速度、剩余时间
//   - 错误检测：基于关键字前缀匹配常见错误信息
//
// 设计说明：
//   - 所有方法均为静态方法，无状态依赖，线程安全
//   - 解析逻辑需要兼容不同 sftp 实现的输出格式差异
// ============================================================================

import Foundation

/// SFTP 命令输出解析器
///
/// 提供一组静态方法，将 sftp 进程的文本输出解析为结构化数据。
/// 所有方法均为无状态的纯函数，可从任意线程安全调用。
///
/// ## 主要功能
/// - `isPrompt(_:)`: 检测 sftp> 提示符，用于判断命令是否执行完成
/// - `parseDirectoryListing(_:)`: 解析 `ls -la` 输出为 `[SFTPFileEntry]`
/// - `parsePwd(_:)`: 解析 `pwd` 输出获取当前远程路径
/// - `parseTransferProgress(_:)`: 解析传输进度信息
/// - `detectError(_:)`: 检测输出中的错误信息
struct SFTPOutputParser {

    // MARK: - 提示符检测

    /// 检测输出文本中是否包含 sftp> 提示符
    ///
    /// 检测策略：取最后一个非空行，判断其去除首尾空格后是否等于 "sftp>"。
    /// 这种策略可以正确处理命令输出后跟提示符的情况，
    /// 也能处理提示符前有空行的情况。
    ///
    /// - Parameter text: 需要检测的文本
    /// - Returns: 若最后一个非空行为 "sftp>" 则返回 true
    static func isPrompt(_ text: String) -> Bool {
        let lines = text.components(separatedBy: .newlines)
        // 找到最后一个非空行（跳过尾部空行）
        guard let lastLine = lines.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return false
        }
        return lastLine.trimmingCharacters(in: .whitespaces) == "sftp>"
    }

    // MARK: - 目录列表解析

    /// 解析 `ls -la` 命令的输出为文件条目数组
    ///
    /// 解析流程：
    /// 1. 按换行符分割输出为多行
    /// 2. 过滤掉空行、sftp> 提示符行、"total xxx" 汇总行
    /// 3. 对每一行调用 `parseLsLine` 解析为 `SFTPFileEntry`
    /// 4. 跳过 `.` 和 `..` 目录条目
    /// 5. 排序：目录在前，同类型按名称字母排序（不区分大小写）
    ///
    /// - Parameter output: `ls -la` 命令的完整输出文本
    /// - Returns: 排序后的文件条目数组
    static func parseDirectoryListing(_ output: String) -> [SFTPFileEntry] {
        var entries: [SFTPFileEntry] = []
        let lines = output.components(separatedBy: .newlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 跳过空行、提示符行和汇总行（如 "total 128"）
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("sftp>"),
                  !trimmed.hasPrefix("total ") else { continue }

            if let entry = parseLsLine(trimmed) {
                // 跳过当前目录（.）和父目录（..）
                if entry.name == "." || entry.name == ".." { continue }
                entries.append(entry)
            }
        }

        // 排序规则：目录排在文件前面，同类型内按名称字母排序
        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// 解析单行 `ls -la` 输出为文件条目
    ///
    /// 输入格式示例：
    /// ```
    /// -rw-r--r--    1 user     group        1234 Jan 30 12:00 filename
    /// drwxr-xr-x    2 user     group        4096 Jan 30 12:00 dirname
    /// ```
    ///
    /// 字段说明（按空格分割，最多分割 8 次以保留可能含空格的文件名）：
    /// - [0] 权限字符串（如 -rw-r--r-- 或 drwxr-xr-x）
    /// - [1] 硬链接数
    /// - [2] 所有者
    /// - [3] 所属组
    /// - [4] 文件大小（字节）
    /// - [5] 月份
    /// - [6] 日期
    /// - [7] 时间或年份
    /// - [8] 文件名（可能包含空格和路径前缀）
    ///
    /// - Parameter line: 单行 ls -la 输出
    /// - Returns: 解析成功返回 `SFTPFileEntry`，格式不匹配返回 nil
    private static func parseLsLine(_ line: String) -> SFTPFileEntry? {
        // 按空格分割，最多分割 8 次：前 8 个字段独立，第 9 个字段保留完整文件名
        let components = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
        // 至少需要 9 个组件（权限 + 链接数 + 用户 + 组 + 大小 + 月 + 日 + 时间 + 文件名）
        guard components.count >= 9 else { return nil }

        let permissions = String(components[0])
        let owner = String(components[2])
        let group = String(components[3])
        let size = Int64(components[4]) ?? 0
        // 将月、日、时间拼接为日期字符串
        let dateStr = "\(components[5]) \(components[6]) \(components[7])"
        var name = String(components[8])

        // 某些 sftp 实现会在文件名中包含完整路径，需要提取最后一个路径组件
        if name.contains("/") {
            name = (name as NSString).lastPathComponent
        }

        // 通过权限字符串首字符判断是否为目录：'d' 表示目录
        let isDirectory = permissions.hasPrefix("d")

        return SFTPFileEntry(
            name: name,
            isDirectory: isDirectory,
            size: size,
            permissions: permissions,
            modifiedDate: dateStr,
            owner: owner,
            group: group
        )
    }

    // MARK: - 工作目录解析

    /// 解析 `pwd` 命令的输出，提取远程工作目录路径
    ///
    /// 支持两种输出格式：
    /// 1. 标准格式：`Remote working directory: /path/to/dir`
    /// 2. 简洁格式：直接输出路径，如 `/home/user`（某些 sftp 实现）
    ///
    /// - Parameter output: `pwd` 命令的完整输出文本
    /// - Returns: 解析出的路径字符串，解析失败返回 nil
    static func parsePwd(_ output: String) -> String? {
        let lines = output.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 匹配标准格式："Remote working directory: /path"
            if trimmed.hasPrefix("Remote working directory:") {
                return trimmed
                    .replacingOccurrences(of: "Remote working directory:", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            // 匹配简洁格式：以 "/" 开头且不含空格的行视为路径
            if trimmed.hasPrefix("/") && !trimmed.contains(" ") {
                return trimmed
            }
        }
        return nil
    }

    // MARK: - 传输进度解析

    /// 解析文件传输进度信息
    ///
    /// sftp 传输进度输出格式示例：
    /// ```
    /// filename   100%  123KB  1.2MB/s  00:00
    /// filename    50%   62KB  512KB/s  00:01
    /// ```
    ///
    /// 使用正则表达式匹配进度行，提取百分比、已传输量、速度和剩余时间。
    /// 正则模式：`(\S+)\s+(\d+)%\s+(\S+)\s+(\S+)\s+(\S+)`
    /// - 捕获组 1：文件名
    /// - 捕获组 2：百分比数值
    /// - 捕获组 3：已传输量（如 123KB）
    /// - 捕获组 4：传输速度（如 1.2MB/s）
    /// - 捕获组 5：剩余时间（如 00:01）
    ///
    /// - Parameter text: 包含进度信息的文本
    /// - Returns: 解析成功返回 `TransferProgress`，格式不匹配返回 nil
    static func parseTransferProgress(_ text: String) -> TransferProgress? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)

        // 正则匹配传输进度行
        let pattern = #"(\S+)\s+(\d+)%\s+(\S+)\s+(\S+)\s+(\S+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else {
            return nil
        }

        // 提取所有捕获组的内容
        let groups = (0..<match.numberOfRanges).compactMap { i -> String? in
            guard let range = Range(match.range(at: i), in: trimmed) else { return nil }
            return String(trimmed[range])
        }

        // 至少需要 4 个组（完整匹配 + 文件名 + 百分比 + 已传输量）
        guard groups.count >= 4 else { return nil }

        return TransferProgress(
            fileName: groups[1],
            percent: Int(groups[2]) ?? 0,
            transferred: groups[3],
            speed: groups.count >= 5 ? groups[4] : "",
            eta: groups.count >= 6 ? groups[5] : ""
        )
    }

    /// 传输进度数据结构
    struct TransferProgress {
        /// 传输文件名（可能包含路径）
        let fileName: String
        /// 传输完成百分比（0-100）
        let percent: Int
        /// 已传输数据量（如 "123KB"、"1.2MB"）
        let transferred: String
        /// 传输速度（如 "1.2MB/s"）
        let speed: String
        /// 预计剩余时间（如 "00:01"）
        let eta: String
    }

    // MARK: - 错误检测

    /// 检测 sftp 输出中的错误信息
    ///
    /// 基于关键字匹配策略检测常见 sftp 错误。
    /// 遍历预定义的错误前缀列表，若输出中包含任一关键字则视为错误。
    ///
    /// 已识别的错误关键字：
    /// - `Couldn't`: 操作失败（如 Couldn't stat remote file）
    /// - `No such file`: 文件或目录不存在
    /// - `Permission denied`: 权限不足
    /// - `Failure`: 通用失败
    /// - `Connection closed`: 连接被关闭
    /// - `Connection reset`: 连接被重置
    /// - `Network is unreachable`: 网络不可达
    ///
    /// - Parameter text: 需要检测的输出文本
    /// - Returns: 若检测到错误则返回包含错误信息的文本，否则返回 nil
    static func detectError(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // 预定义的错误关键字列表
        let errorPrefixes = [
            "Couldn't",
            "No such file",
            "Permission denied",
            "Failure",
            "Connection closed",
            "Connection reset",
            "Network is unreachable",
        ]
        // 遍历关键字，检查输出中是否包含任一错误标识
        for prefix in errorPrefixes {
            if trimmed.contains(prefix) {
                return trimmed
            }
        }
        return nil
    }
}
