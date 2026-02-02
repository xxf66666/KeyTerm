//
//  SettingsView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// ============================================================================
// 设置主视图模块
//
// 本文件实现应用的设置窗口入口视图，采用 macOS 原生 TabView 标签页布局，
// 将各设置子模块组织为独立标签：
// - Appearance（外观）：终端主题、字体大小、语言设置
// - Identities（身份）：SSH 密钥身份列表管理
// - Import（导入）：从 ~/.ssh/config 导入主机配置
// - Account（账户）：iCloud 账户与同步管理
//
// 本视图通常通过 macOS 的 Settings scene 或菜单项 "Preferences..." 打开。
//
// 依赖关系：
// - ThemePickerView：外观设置标签页
// - IdentityListView：身份管理标签页
// - ImportSSHConfigView：SSH 配置导入标签页
// - AccountSettingsView：账户设置标签页
// ============================================================================

import SwiftUI

// MARK: - 设置主视图

/// 应用设置主视图
///
/// 使用 macOS 原生 `TabView` 组织四个设置标签页，
/// 每个标签页对应一个独立的设置功能模块。
/// 窗口固定大小为 600x520，适合设置类内容的紧凑展示。
///
/// 线程要求：运行在主线程（SwiftUI 视图）
struct SettingsView: View {
    var body: some View {
        TabView {
            /// 外观设置标签页：终端主题选择、字体大小调节、语言切换
            ThemePickerView()
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            /// 身份管理标签页：SSH 密钥列表、导入私钥、查看详情
            IdentityListView()
                .tabItem {
                    Label("Identities", systemImage: "key")
                }

            /// SSH 配置导入标签页：从 ~/.ssh/config 导入主机
            ImportSSHConfigView()
                .tabItem {
                    Label("Import", systemImage: "square.and.arrow.down")
                }

            /// 账户设置标签页：iCloud 登录、同步管理、数据清理
            AccountSettingsView()
                .tabItem {
                    Label("Account", systemImage: "person.crop.circle")
                }
        }
        .frame(width: 600, height: 520)
    }
}
