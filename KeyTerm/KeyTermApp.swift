//
//  KeyTermApp.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 应用入口模块
// ----------------------------------------------------------------------------
// 本文件是 KeyTerm 应用的主入口点，负责：
// 1. 定义 SwiftUI App 生命周期（@main）
// 2. 初始化全局状态（AppState）和语言设置
// 3. 配置主窗口（WindowGroup）和设置窗口（Settings）
// 4. 通过 AppDelegate 处理远程推送通知（CloudKit 同步）
// 5. 提供国际化支持的 Locale 修饰器
//
// 线程要求：所有 UI 相关操作在 MainActor 上执行
// 关联组件：AppState（全局状态）、AuthState（认证状态）、SyncEngine（同步引擎）
// ============================================================================

import SwiftUI

// MARK: - 应用入口

/// KeyTerm 应用主结构体
///
/// 作为 SwiftUI 应用的入口点（`@main`），负责创建和管理应用的场景（Scene）。
/// 包含主窗口（终端工作区）和设置窗口两个场景。
///
/// - Note: 通过 `@NSApplicationDelegateAdaptor` 桥接 `AppDelegate`，
///   以支持远程推送通知等 AppKit 生命周期事件。
/// - Important: 在 `init()` 中应用语言设置，确保在任何视图加载之前 Bundle 能正确解析字符串。
@main
struct KeyTermApp: App {
    /// AppKit 应用代理适配器，用于处理远程推送通知等系统事件
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    /// 全局应用状态单例引用，驱动整个应用的 UI 更新
    @State private var appState = AppState.shared

    init() {
        // 在任何视图加载之前应用语言设置，确保 Bundle 能正确解析本地化字符串
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
        AppState.applyProcessLanguage(lang)
    }

    var body: some Scene {
        // 主窗口场景：包含终端工作区的三栏布局
        WindowGroup {
            ContentView()
                .applyLocale(appState.appLocale)
                .task {
                    // 在视图首次出现时异步初始化同步服务
                    await initializeSync()
                }
        }
        .defaultSize(width: 1280, height: 820) // 主窗口默认尺寸

        // 设置窗口场景：通过菜单栏"设置"打开
        Settings {
            SettingsView()
                .applyLocale(appState.appLocale)
        }
    }

    /// 初始化同步服务
    ///
    /// 执行以下操作：
    /// 1. 恢复用户认证会话（从 Keychain 或本地缓存）
    /// 2. 如果用户已登录，启用同步引擎并注册远程推送通知
    ///
    /// - Note: 该方法在应用启动时由 `.task` 修饰器异步调用
    private func initializeSync() async {
        // 恢复认证会话（检查是否有已保存的登录状态）
        await AuthState.shared.restoreSession()

        // 如果用户已登录，启动 CloudKit 同步并注册推送通知
        if AuthState.shared.isLoggedIn {
            await SyncEngine.shared.enable()
            NSApplication.shared.registerForRemoteNotifications()
        }
    }
}

// MARK: - 应用代理

/// AppKit 应用代理
///
/// 处理 macOS 应用级别的系统回调事件，主要用于远程推送通知。
/// 通过 `@NSApplicationDelegateAdaptor` 与 SwiftUI 生命周期桥接。
///
/// - Note: CloudKit 订阅变更通知通过 APNs 推送到设备，
///   收到通知后触发 `SyncEngine` 拉取最新数据。
class AppDelegate: NSObject, NSApplicationDelegate {
    /// 远程推送通知注册成功回调
    ///
    /// - Parameter deviceToken: APNs 设备令牌
    /// - Note: CloudKit 自动处理令牌注册，此处无需额外逻辑
    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // CloudKit 自动处理令牌注册，无需手动操作
    }

    /// 远程推送通知注册失败回调
    ///
    /// - Parameter error: 注册失败的错误信息
    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[KeyTerm] Failed to register for remote notifications: \(error)")
    }

    /// 收到远程推送通知回调
    ///
    /// 当 CloudKit 数据发生变更时，APNs 会推送通知到设备。
    /// 收到通知后，在主线程上触发同步引擎拉取最新数据。
    ///
    /// - Parameter userInfo: 通知的有效载荷（CloudKit 变更信息）
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        // 在主线程上触发同步引擎处理远程通知
        Task { @MainActor in
            await SyncEngine.shared.handleRemoteNotification()
        }
    }
}

// MARK: - 国际化区域修饰器

/// 国际化区域修饰器
///
/// 将指定的 `Locale` 注入到 SwiftUI 视图的环境中，
/// 用于动态切换应用的显示语言。
///
/// - Note: 当 `locale` 为 `nil` 时，使用系统默认区域设置
private struct LocaleModifier: ViewModifier {
    /// 要应用的区域设置，`nil` 表示使用系统默认
    let locale: Locale?

    func body(content: Content) -> some View {
        if let locale {
            // 有指定区域时，注入到环境中覆盖系统默认
            content.environment(\.locale, locale)
        } else {
            // 无指定区域时，保持系统默认设置
            content
        }
    }
}

/// View 扩展：提供应用区域设置的便捷方法
extension View {
    /// 应用指定的国际化区域设置
    ///
    /// - Parameter locale: 要应用的区域设置，`nil` 表示使用系统默认
    /// - Returns: 应用了区域设置的视图
    func applyLocale(_ locale: Locale?) -> some View {
        modifier(LocaleModifier(locale: locale))
    }
}
