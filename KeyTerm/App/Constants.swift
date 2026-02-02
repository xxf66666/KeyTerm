//
//  Constants.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// =============================================================================
// 模块说明：全局常量定义
//
// 集中管理 KeyTerm 应用中所有硬编码的常量值，按功能模块分组为嵌套枚举。
// 使用枚举而非结构体，是为了防止被意外实例化（枚举无 case 时不可实例化）。
//
// 分组包含：
//   - App：应用基本信息（名称、Bundle ID）
//   - SSH：SSH 连接默认参数
//   - UI：界面布局尺寸约束
//   - Keychain：钥匙串服务标识
//   - Terminal：终端显示参数
//   - Recording：终端录制参数
//   - SFTP：SFTP 连接参数
//   - CloudKit：iCloud 同步配置
//   - Auth：认证状态持久化键名
// =============================================================================

import Foundation

/// 应用全局常量集合，按功能模块分组为嵌套枚举
enum Constants {
    /// 应用基本信息
    enum App {
        /// 应用显示名称
        static let name = "KeyTerm"
        /// 应用 Bundle Identifier，用于 Keychain 服务标识等
        static let bundleId = "com.xxf.KeyTerm"
    }

    /// SSH 连接相关默认值
    enum SSH {
        /// 默认 SSH 端口号
        static let defaultPort = 22
        /// 默认登录用户名
        static let defaultUser = "root"
        /// 系统 SSH 客户端可执行文件路径
        static let sshPath = "/usr/bin/ssh"
    }

    /// 界面布局尺寸常量
    enum UI {
        /// 侧边栏最小宽度（像素）
        static let sidebarMinWidth: CGFloat = 180
        /// 侧边栏理想宽度（像素）
        static let sidebarIdealWidth: CGFloat = 220
        /// 侧边栏最大宽度（像素）
        static let sidebarMaxWidth: CGFloat = 280
        /// 中间内容区最小宽度（像素），用于主机详情/编辑区域
        static let contentMinWidth: CGFloat = 260
        /// 中间内容区理想宽度（像素）
        static let contentIdealWidth: CGFloat = 280
        /// 中间内容区最大宽度（像素）
        static let contentMaxWidth: CGFloat = 400
        /// 终端区域最小宽度（像素），确保终端有足够的显示空间
        static let terminalMinWidth: CGFloat = 400
        /// 窗口最小宽度（像素），防止窗口缩得过小导致布局异常
        static let windowMinWidth: CGFloat = 800
        /// 窗口最小高度（像素）
        static let windowMinHeight: CGFloat = 600
        /// 侧边栏自动折叠阈值：窗口宽度低于此值时自动隐藏侧边栏以节省空间
        static let sidebarAutoCollapseWidth: CGFloat = 1100
    }

    /// Keychain 钥匙串相关常量
    enum Keychain {
        /// Keychain 服务标识符，用于区分本应用存储的凭证条目
        static let service = "com.xxf.KeyTerm"
    }

    /// 终端显示相关常量
    enum Terminal {
        /// 终端默认字体大小（单位：pt）
        static let defaultFontSize: CGFloat = 14
        /// 终端最小字体大小（单位：pt），限制用户缩小字体的下限
        static let minFontSize: CGFloat = 10
        /// 终端最大字体大小（单位：pt），限制用户放大字体的上限
        static let maxFontSize: CGFloat = 24
    }

    /// 终端录制（asciicast）相关常量
    enum Recording {
        /// 录制数据读取缓冲区大小（字节），每次从 PTY 读取的最大数据量
        static let bufferSize = 4096
        /// 录制数据刷写磁盘的间隔（秒），平衡实时性和磁盘写入频率
        static let flushInterval: TimeInterval = 0.2
        /// 录制文件扩展名，使用 asciicast 格式的 .cast 后缀
        static let fileExtension = "cast"
    }

    /// SFTP 文件传输相关常量
    enum SFTP {
        /// 系统 SFTP 客户端可执行文件路径
        static let sftpPath = "/usr/bin/sftp"
        /// SFTP 命令执行的默认超时时间（秒）
        static let defaultTimeout: TimeInterval = 30
        /// SFTP 命令提示符后缀，用于检测命令执行完成
        static let promptSuffix = "sftp>"
    }

    /// CloudKit iCloud 同步相关常量
    enum CloudKit {
        /// iCloud 容器标识符
        static let containerIdentifier = "iCloud.com.xxf.KeyTerm"
        /// CloudKit 自定义区域名称，用于存放同步数据
        static let zoneName = "KeyTermZone"
        /// CloudKit 订阅 ID，用于接收远端数据变更推送
        static let subscriptionID = "KeyTermChanges"
    }

    /// 用户认证状态持久化键名，存储于 UserDefaults
    enum Auth {
        /// 用户唯一 ID 的存储键
        static let userIdKey = "auth_user_id"
        /// 用户邮箱的存储键
        static let userEmailKey = "auth_user_email"
        /// 用户显示名称的存储键
        static let userDisplayNameKey = "auth_user_display_name"
        /// 认证提供方（如 Apple Sign In）的存储键
        static let providerKey = "auth_provider"
        /// 是否启用同步的开关存储键
        static let isSyncEnabledKey = "sync_enabled"
        /// 是否启用钥匙串同步的开关存储键
        static let isKeychainSyncEnabledKey = "keychain_sync_enabled"
        /// 最后一次同步时间的存储键
        static let lastSyncDateKey = "last_sync_date"
        /// CloudKit 服务端变更令牌的存储键，用于增量同步
        static let serverChangeTokenKey = "server_change_token"
    }
}
