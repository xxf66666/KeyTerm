//
//  ConflictResolver.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// ConflictResolver — iCloud 同步冲突解决器
//
// 职责：
//   当本地推送到 CloudKit 时遇到 serverRecordChanged 错误
//   （即本地和服务端同时修改了同一条记录），负责决定保留哪一方的数据。
//
// 冲突解决策略：Last-Writer-Wins（最后写入者胜出）
//   - 比较本地和服务端记录的 updatedAt 字段（或 modificationDate 作为回退）
//   - 时间戳较新的一方"胜出"，其字段值被保留
//   - 如果本地胜出：将本地字段复制到服务端记录上（保留服务端的 change tag）
//   - 如果服务端胜出：直接使用服务端记录
//
// 为什么始终返回 server record？
//   CloudKit 的冲突处理机制要求：解决冲突后必须基于服务端记录（含最新 change tag）
//   重新提交。如果基于本地记录提交，会再次触发冲突。因此即使本地胜出，
//   也是将本地字段"写到"服务端记录上，然后返回服务端记录。
//
// 线程安全：
//   - 标记 Sendable，resolve 方法是纯函数，可安全并发调用
//
// 关联组件：
//   - SyncEngine.pushWithRetry()：在推送冲突时调用本解决器
// ============================================================================

import CloudKit
import Foundation

/// iCloud 同步冲突解决器，使用 Last-Writer-Wins 策略处理推送冲突。
///
/// 当多台设备同时修改同一条记录时，CloudKit 会返回 `serverRecordChanged` 错误。
/// 此解决器比较两方的时间戳，保留较新的修改。
///
/// - Note: 始终返回基于服务端记录（server record）的结果，因为服务端记录包含
///         最新的 change tag，是 CloudKit 冲突处理机制所要求的
struct ConflictResolver: Sendable {

    /// 解决本地记录与服务端记录之间的冲突。
    ///
    /// 使用 Last-Writer-Wins 策略：
    /// 1. 分别获取本地和服务端的时间戳（优先使用 `updatedAt` 字段，回退到 `modificationDate`）
    /// 2. 比较时间戳，较新的一方胜出
    /// 3. 如果本地胜出（`localDate >= serverDate`）：
    ///    将本地的所有字段值复制到服务端记录上，保留服务端的系统字段（change tag）
    /// 4. 如果服务端胜出（`serverDate > localDate`）：
    ///    直接返回服务端记录，放弃本地修改
    ///
    /// - Parameters:
    ///   - local: 本地版本的 CKRecord（推送失败的记录）
    ///   - server: 服务端最新版本的 CKRecord（从错误信息中获取）
    /// - Returns: 解决冲突后的 CKRecord（始终基于 server record，包含正确的 change tag）
    func resolve(local: CKRecord, server: CKRecord) -> CKRecord {
        // 获取时间戳：优先使用业务层的 updatedAt，回退到 CKRecord 的 modificationDate
        let localDate = local["updatedAt"] as? Date ?? local.modificationDate ?? .distantPast
        let serverDate = server["updatedAt"] as? Date ?? server.modificationDate ?? .distantPast

        if localDate >= serverDate {
            // 本地胜出：将本地所有自定义字段复制到服务端记录上
            // 必须基于 server record 提交（它包含最新的 change tag）
            for key in local.allKeys() {
                server[key] = local[key]
            }
            return server
        } else {
            // 服务端胜出：保留服务端记录，放弃本地修改
            return server
        }
    }
}
