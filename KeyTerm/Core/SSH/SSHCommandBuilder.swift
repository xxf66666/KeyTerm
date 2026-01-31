//
//  SSHCommandBuilder.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

/// Builds SSH command arguments from Host configuration
struct SSHCommandBuilder {
    /// The SSH executable path
    static let sshPath = "/usr/bin/ssh"

    /// Build SSH command arguments for a host
    /// - Parameter host: The host to connect to
    /// - Returns: Array of command arguments (not including ssh path)
    static func buildArguments(for host: Host) -> [String] {
        var args: [String] = []

        // Port (if not default)
        if host.port != 22 {
            args.append("-p")
            args.append(String(host.port))
        }

        // ProxyJump
        if let proxyJump = host.proxyJump, !proxyJump.isEmpty {
            args.append("-J")
            args.append(proxyJump)
        }

        // Keep alive options
        args.append("-o")
        args.append("ServerAliveInterval=60")
        args.append("-o")
        args.append("ServerAliveCountMax=3")

        // Disable strict host key checking for new hosts (we handle it in UI)
        // Note: We actually want to handle host key verification in the app
        // args.append("-o")
        // args.append("StrictHostKeyChecking=accept-new")

        // User@Host
        let userPart = host.user.map { "\($0)@" } ?? ""
        args.append("\(userPart)\(host.hostname)")

        return args
    }

    /// Build SSH command arguments with identity
    /// - Parameters:
    ///   - host: The host to connect to
    ///   - identity: The identity to use for authentication
    /// - Returns: Array of command arguments
    static func buildArguments(for host: Host, identity: Identity?) -> [String] {
        var args: [String] = []

        // Resolve identity path if using keyfile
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

        // Add rest of arguments
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// Build SSH command arguments with identity path (legacy)
    /// - Parameters:
    ///   - host: The host to connect to
    ///   - identityPath: Path to the identity file
    /// - Returns: Array of command arguments
    static func buildArguments(for host: Host, identityPath: String?) -> [String] {
        var args: [String] = []

        // Identity file first
        if let path = identityPath, !path.isEmpty {
            args.append("-i")
            args.append(path)
        }

        // Add rest of arguments
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// Build SSH command for port forwarding only (no shell)
    /// - Parameters:
    ///   - host: The host to connect to
    ///   - template: The forward template
    /// - Returns: Array of command arguments
    static func buildForwardArguments(for host: Host, template: ForwardTemplate) -> [String] {
        var args: [String] = []

        // No pseudo-terminal
        args.append("-N")
        args.append("-T")

        // Port forwarding
        switch template.type {
        case .local:
            if let remoteHost = template.remoteHost, let remotePort = template.remotePort {
                let bindAddr = template.bindAddr ?? "127.0.0.1"
                args.append("-L")
                args.append("\(bindAddr):\(template.localPort):\(remoteHost):\(remotePort)")
            }
        case .dynamic:
            let bindAddr = template.bindAddr ?? "127.0.0.1"
            args.append("-D")
            args.append("\(bindAddr):\(template.localPort)")
        }

        // Add host connection arguments
        args.append(contentsOf: buildArguments(for: host))

        return args
    }

    /// The SFTP executable path
    static let sftpPath = "/usr/bin/sftp"

    /// Build SFTP command arguments for a host
    /// Note: SFTP uses -P (uppercase) for port, unlike SSH's -p
    static func buildSFTPArguments(for host: Host, identity: Identity? = nil) -> [String] {
        var args: [String] = []

        // Identity file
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

        // Port (uppercase -P for sftp)
        if host.port != 22 {
            args.append("-P")
            args.append(String(host.port))
        }

        // ProxyJump
        if let proxyJump = host.proxyJump, !proxyJump.isEmpty {
            args.append("-J")
            args.append(proxyJump)
        }

        // User@Host
        let userPart = host.user.map { "\($0)@" } ?? ""
        args.append("\(userPart)\(host.hostname)")

        return args
    }

    /// Generate a copyable SSH command string
    /// - Parameter host: The host
    /// - Returns: Full SSH command string
    static func commandString(for host: Host) -> String {
        let args = buildArguments(for: host)
        return "\(sshPath) \(args.joined(separator: " "))"
    }
}
