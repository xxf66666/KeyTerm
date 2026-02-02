//
//  SyncStatus.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// SyncStatus — iCloud 同步状态枚举
//
// 职责：
//   表示 SyncEngine 当前的同步状态，UI 层通过观察此枚举来显示
//   对应的同步指示器（旋转图标、错误提示、禁用标识等）。
//
// 状态转换：
//   disabled ──(enable)──→ idle
//   idle ──(fullSync/push/pull)──→ syncing
//   syncing ──(成功)──→ idle
//   syncing ──(网络错误)──→ idle（保持 idle，等待自动重试）
//   syncing ──(其他错误)──→ error
//   任意状态 ──(disable)──→ disabled
//
// 关联组件：
//   - SyncEngine：维护和更新此状态
//   - 各 UI 视图：观察此状态以显示同步指示
// ============================================================================

import Foundation

/// iCloud 同步引擎的状态枚举。
///
/// UI 层可通过 `SyncEngine.shared.status` 观察当前状态，
/// 并据此显示同步指示器、错误提示或禁用标识。
enum SyncStatus: String, Sendable {
    /// 空闲状态：同步已启用但当前没有进行中的同步操作，随时可以触发同步
    case idle
    /// 同步中：正在执行拉取或推送操作，UI 通常显示旋转加载指示器
    case syncing
    /// 错误状态：上次同步操作失败（非网络错误），需要用户关注或手动重试
    case error
    /// 已禁用：用户未登录或主动关闭了 iCloud 同步功能
    case disabled
}
