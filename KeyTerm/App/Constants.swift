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
        static let sidebarMinWidth: CGFloat = 200
        static let sidebarIdealWidth: CGFloat = 250
        static let terminalMinWidth: CGFloat = 400
        static let windowMinHeight: CGFloat = 500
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
}
