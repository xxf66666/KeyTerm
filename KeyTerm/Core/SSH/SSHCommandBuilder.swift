//
//  SSHCommandBuilder.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//
// ============================================================================
// SSH 命令构建器模块
//
// 本模块负责根据 Host 配置信息构建 SSH/SFTP 命令行参数。
// 所有方法均为静态方法，无状态，纯函数式设计。
//
// 主要功能：
//   1. buildArguments(for:) — 构建基础 SSH 连接参数
//   2. buildArguments(for:identity:) — 构建带身份认证（私钥）的参数
//   3. buildForwardArguments(for:template:) — 构建端口转发专用参数
//   4. buildSFTPArguments(for:identity:) — 构建 SFTP 连接参数
//   5. commandString(for:) — 生成可复制的完整 SSH 命令字符串
//
// 参数构建规则：
//   - 非默认端口时添加 -p（SSH）或 -P（SFTP）参数
//   - 如有 ProxyJump 配置则添加 -J 参数
//   - 固定添加 ServerAliveInterval=60 和 ServerAliveCountMax=3 保活参数
//   - 用户名以 user@host 格式拼接
//
// 注意：
//   本应用使用系统自带的 /usr/bin/ssh 和 /usr/bin/sftp，
//   不依赖任何第三方 SSH 库，最大程度保证兼容性。
// ============================================================================

import Foundation

// MARK: - SSH 命令构建器

/// SSH 命令参数构建器
///
/// 根据 `Host` 模型和可选的 `Identity`（身份认证信息）构建 SSH/SFTP 命令行参数。
/// 所有方法为纯函数（无副作用），可安全地在任意线程调用。
///
/// **关联组件：**
/// - `Host`：主机配置模型，提供地址、端口、用户名等信息
/// - `Identity`：身份认证模型，提供私钥路径
/// - `IdentityRepository`：解析 Identity 的实际文件路径（处理安全书签）
/// - `ForwardTemplate`：端口转发配置模板
struct SSHCommandBuilder {
    /// SSH 可执行文件路径（使用系统自带的 OpenSSH）
    static let sshPath = "/usr/bin/ssh"

    /// 构建基础 SSH 命令参数
    ///
    /// 根据 Host 配置生成不包含身份认证信息的基础参数列表。
    /// 参数构建顺序：端口 → ProxyJump → 保活选项 → 用户@主机
    ///
    /// - Parameter host: 主机配置
    /// - Returns: 命令参数数组（不包含 ssh 路径本身）
    static func buildArguments(for host: Host) -> [String] {
        var args: [String] = []

        // -p 端口号（仅在非默认端口 22 时添加）
        if host.port != 22 {
            args.append("-p")
            args.append(String(host.port))
        }

        // -J ProxyJump 跳板机配置（通过中间主机建立连接）
        if let proxyJump = host.proxyJump, !proxyJump.isEmpty {
            args.append("-J")
            args.append(proxyJump)
        }

        // -o ServerAliveInterval=60：每 60 秒发送保活包
        // -o ServerAliveCountMax=3：连续 3 次无响应则断开连接
        // 合计最长 180 秒无响应才断开，防止空闲连接被中间设备关闭
        args.append("-o")
        args.append("ServerAliveInterval=60")
        args.append("-o")
        args.append("ServerAliveCountMax=3")

        // 追加额外 SSH 选项（来自 UI 或导入配置）
        args.append(contentsOf: extraOptionArguments(for: host))

        // 注意：主机密钥验证由应用内 UI 处理，不在此设置 StrictHostKeyChecking
        // args.append("-o")
        // args.append("StrictHostKeyChecking=accept-new")

        // 拼接 user@hostname 格式的目标地址
        let userPart = host.user.map { "\($0)@" } ?? ""
        args.append("\(userPart)\(host.hostname)")

        return args
    }

    /// 构建带身份认证（私钥）的 SSH 命令参数
    ///
    /// 在基础参数前添加 `-i` 私钥路径参数。私钥路径通过 `IdentityRepository`
    /// 解析安全书签（Security-Scoped Bookmark）获取实际文件路径。
    ///
    /// - Parameters:
    ///   - host: 主机配置
    ///   - identity: 身份认证信息（如为 nil 或非 keyfile 类型则忽略）
    /// - Returns: 命令参数数组
    static func buildArguments(for host: Host, identity: Identity?) -> [String] {
        var args: [String] = []

        // 解析私钥文件路径（仅 keyfile 类型的身份认证）
        if let identity = identity, identity.type == .keyfile {
            do {
                let path = try IdentityRepository.shared.resolvePath(for: identity)
                if let url = path {
                    // -i 指定私钥文件路径
                    args.append("-i")
                    args.append(url.path)
                }
            } catch {
                print("Failed to resolve identity path: \(error)")
            }
        }

        // 追加基础连接参数
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// 构建带私钥路径的 SSH 命令参数（旧版兼容接口）
    ///
    /// 直接接受私钥文件路径字符串，不通过 IdentityRepository 解析。
    /// 保留此接口用于向后兼容。
    ///
    /// - Parameters:
    ///   - host: 主机配置
    ///   - identityPath: 私钥文件路径（如为 nil 或空字符串则忽略）
    /// - Returns: 命令参数数组
    static func buildArguments(for host: Host, identityPath: String?) -> [String] {
        var args: [String] = []

        // -i 指定私钥文件路径
        if let path = identityPath, !path.isEmpty {
            args.append("-i")
            args.append(path)
        }

        // 追加基础连接参数
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// 构建端口转发专用 SSH 命令参数
    ///
    /// 生成仅用于端口转发的参数，不分配远程 shell（-N -T 选项）。
    ///
    /// **端口转发类型说明：**
    /// - 本地转发（-L）：将本地端口的流量转发到远程主机的指定端口
    ///   格式：`-L [绑定地址:]本地端口:远程主机:远程端口`
    ///   例如：`-L 127.0.0.1:8080:db.internal:3306` 将本地 8080 端口转发到远程数据库
    ///
    /// - 动态转发（-D）：在本地端口创建 SOCKS5 代理
    ///   格式：`-D [绑定地址:]本地端口`
    ///   例如：`-D 127.0.0.1:1080` 创建本地 SOCKS5 代理
    ///
    /// - Parameters:
    ///   - host: 主机配置
    ///   - template: 端口转发配置模板
    /// - Returns: 命令参数数组
    static func buildForwardArguments(for host: Host, template: ForwardTemplate) -> [String] {
        var args: [String] = []

        // -N：不执行远程命令（仅用于转发）
        args.append("-N")
        // -T：禁用伪终端分配（转发不需要终端）
        args.append("-T")

        // 根据转发类型构建参数
        switch template.type {
        case .local:
            // 本地端口转发：-L [绑定地址:]本地端口:远程主机:远程端口
            if let remoteHost = template.remoteHost, let remotePort = template.remotePort {
                let bindAddr = template.bindAddr ?? "127.0.0.1"
                args.append("-L")
                args.append("\(bindAddr):\(template.localPort):\(remoteHost):\(remotePort)")
            }
        case .dynamic:
            // 动态端口转发（SOCKS5 代理）：-D [绑定地址:]本地端口
            let bindAddr = template.bindAddr ?? "127.0.0.1"
            args.append("-D")
            args.append("\(bindAddr):\(template.localPort)")
        }

        // 追加基础连接参数（端口、保活等）
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// SFTP 可执行文件路径（使用系统自带的 SFTP 客户端）
    static let sftpPath = "/usr/bin/sftp"

    /// 构建 SFTP 命令参数
    ///
    /// 注意：SFTP 的端口参数使用大写 `-P`，与 SSH 的小写 `-p` 不同。
    ///
    /// - Parameters:
    ///   - host: 主机配置
    ///   - identity: 身份认证信息（可选）
    /// - Returns: SFTP 命令参数数组
    static func buildSFTPArguments(for host: Host, identity: Identity? = nil) -> [String] {
        var args: [String] = []

        // -i 私钥文件路径
        if let identity = identity, identity.type == .keyfile {
            do {
                let path = try IdentityRepository.shared.resolvePath(for: identity)
                if let url = path {
                    args.append("-i")
                    args.append(url.path)
                }
            } catch {
                print("Failed to resolve identity path: \(error)")
            }
        }

        // -P 端口号（注意：SFTP 使用大写 -P，SSH 使用小写 -p）
        if host.port != 22 {
            args.append("-P")
            args.append(String(host.port))
        }

        // -J ProxyJump 跳板机配置
        if let proxyJump = host.proxyJump, !proxyJump.isEmpty {
            args.append("-J")
            args.append(proxyJump)
        }

        // 追加额外 SSH 选项（sftp 支持通过 -o 透传 ssh 选项）
        args.append(contentsOf: extraOptionArguments(for: host))

        // 拼接 user@hostname 目标地址
        let userPart = host.user.map { "\($0)@" } ?? ""
        args.append("\(userPart)\(host.hostname)")

        return args
    }

    /// 生成可复制的完整 SSH 命令字符串
    ///
    /// 将 SSH 路径和参数拼接为一个完整的命令行字符串，
    /// 用户可以复制到系统终端中直接执行。
    ///
    /// - Parameter host: 主机配置
    /// - Returns: 完整的 SSH 命令字符串（如 `/usr/bin/ssh -p 2222 user@host`）
    static func commandString(for host: Host) -> String {
        let args = buildArguments(for: host)
        return "\(sshPath) \(args.joined(separator: " "))"
    }

    // MARK: - Extra Options

    private static func extraOptionArguments(for host: Host) -> [String] {
        guard let raw = host.extraOptions?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return []
        }

        if let options = parseExtraOptionsJSON(raw) {
            var args: [String] = []
            for key in options.keys.sorted() {
                if key.lowercased() == "proxycommand",
                   let proxyJump = host.proxyJump,
                   !proxyJump.isEmpty {
                    continue
                }
                if let value = options[key] {
                    args.append("-o")
                    args.append("\(key)=\(value)")
                }
            }
            return args
        }

        return splitArgumentString(raw)
    }

    private static func parseExtraOptionsJSON(_ raw: String) -> [String: String]? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var result: [String: String] = [:]
        for (key, value) in json {
            if let str = value as? String {
                result[key] = str
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func splitArgumentString(_ raw: String) -> [String] {
        var args: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var escape = false

        for char in raw {
            if escape {
                current.append(char)
                escape = false
                continue
            }

            if char == "\\" && !inSingle {
                escape = true
                continue
            }

            if char == "\"" && !inSingle {
                inDouble.toggle()
                continue
            }

            if char == "'" && !inDouble {
                inSingle.toggle()
                continue
            }

            if char.isWhitespace && !inSingle && !inDouble {
                if !current.isEmpty {
                    args.append(current)
                    current = ""
                }
                continue
            }

            current.append(char)
        }

        if !current.isEmpty {
            args.append(current)
        }

        return args
    }
}
