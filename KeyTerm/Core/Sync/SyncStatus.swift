//
//  SyncStatus.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import Foundation

enum SyncStatus: String, Sendable {
    case idle
    case syncing
    case error
    case disabled
}
