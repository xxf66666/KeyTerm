//
//  Constants.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

enum Constants {
    /// App Info
    enum App {
        static let name = "KeyTerm"
        static let bundleId = "com.xxf.KeyTerm"
    }

    /// SSH Defaults
    enum SSH {
        static let defaultPort = 22
        static let defaultUser = "root"
        static let sshPath = "/usr/bin/ssh"
    }

    /// UI
    enum UI {
        static let sidebarMinWidth: CGFloat = 180
        static let sidebarIdealWidth: CGFloat = 220
        static let sidebarMaxWidth: CGFloat = 280
        static let contentMinWidth: CGFloat = 260
        static let contentIdealWidth: CGFloat = 280
        static let contentMaxWidth: CGFloat = 400
        static let terminalMinWidth: CGFloat = 400
        static let windowMinWidth: CGFloat = 800
        static let windowMinHeight: CGFloat = 600
        /// Below this width the sidebar auto-collapses to save space
        static let sidebarAutoCollapseWidth: CGFloat = 1100
    }

    /// Keychain
    enum Keychain {
        static let service = "com.xxf.KeyTerm"
    }

    /// Terminal
    enum Terminal {
        static let defaultFontSize: CGFloat = 14
        static let minFontSize: CGFloat = 10
        static let maxFontSize: CGFloat = 24
    }

    /// Recording
    enum Recording {
        static let bufferSize = 4096
        static let flushInterval: TimeInterval = 0.2
        static let fileExtension = "cast"
    }

    /// SFTP
    enum SFTP {
        static let sftpPath = "/usr/bin/sftp"
        static let defaultTimeout: TimeInterval = 30
        static let promptSuffix = "sftp>"
    }

    /// CloudKit
    enum CloudKit {
        static let containerIdentifier = "iCloud.com.xxf.KeyTerm"
        static let zoneName = "KeyTermZone"
        static let subscriptionID = "KeyTermChanges"
    }

    /// Auth
    enum Auth {
        static let userIdKey = "auth_user_id"
        static let userEmailKey = "auth_user_email"
        static let userDisplayNameKey = "auth_user_display_name"
        static let providerKey = "auth_provider"
        static let isSyncEnabledKey = "sync_enabled"
        static let isKeychainSyncEnabledKey = "keychain_sync_enabled"
        static let lastSyncDateKey = "last_sync_date"
        static let serverChangeTokenKey = "server_change_token"
    }
}
