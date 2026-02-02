//
//  ThemePickerView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// ============================================================================
// 主题选择器视图模块
//
// 本文件实现终端外观设置界面，包含：
// - 应用语言选择（系统默认 / English / 简体中文）
// - 终端主题网格选择器（预览背景色、前景色、ANSI 色条）
// - 终端字体大小调节滑块（含实时预览）
//
// 同时定义了辅助视图：
// - ThemeCard：单个主题的预览卡片（终端文字预览 + ANSI 色条 + 主题名称）
//
// 依赖关系：
// - AppState：全局状态，存储选中的主题 ID、字体大小、语言设置
// - TerminalTheme：终端主题数据模型，提供所有预定义主题
// - Constants.Terminal：终端相关常量（最小/最大字体大小）
// ============================================================================

import SwiftUI
import SwiftTerm

// MARK: - 主题选择器视图

/// 终端外观与主题设置视图
///
/// 作为设置页 "Appearance" 标签的主视图，提供三部分设置：
/// 1. Language —— 应用语言切换（系统/英文/中文）
/// 2. Terminal Theme —— 自适应网格布局的主题选择器
/// 3. Font —— 字体大小滑块调节及实时预览
///
/// 所有设置通过 `AppState` 全局状态持久化。
///
/// 线程要求：运行在主线程（SwiftUI 视图）
struct ThemePickerView: View {
    /// 全局应用状态，管理主题、字体、语言等外观设置
    @State private var appState = AppState.shared

    /// 主题网格列定义：自适应列宽，最小 160pt，最大 200pt，间距 16pt
    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // ---- 语言设置分区 ----
                Section {
                    Picker(String(localized: "Language"), selection: $appState.appLanguage) {
                        /// 跟随系统语言
                        Text(String(localized: "System Default")).tag("system")
                        /// 英文
                        Text("English").tag("en")
                        /// 简体中文
                        Text("简体中文").tag("zh-Hans")
                    }
                    .pickerStyle(.radioGroup)
                } header: {
                    Text(String(localized: "Language"))
                        .font(.headline)
                }

                Divider()

                // ---- 终端主题选择分区 ----
                Section {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(TerminalTheme.allThemes) { theme in
                            ThemeCard(
                                theme: theme,
                                isSelected: appState.selectedThemeId == theme.id
                            ) {
                                // 点击选中主题，带动画过渡
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    appState.selectedThemeId = theme.id
                                }
                            }
                        }
                    }
                } header: {
                    Text("Terminal Theme")
                        .font(.headline)
                }

                Divider()

                // ---- 字体大小设置分区 ----
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        // 标题行：标签 + 当前数值
                        HStack {
                            Text("Font Size")
                            Spacer()
                            Text("\(Int(appState.terminalFontSize)) pt")
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        // 滑块：两端显示小/大字母 "A" 作为视觉提示
                        HStack(spacing: 12) {
                            Text("A")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)

                            Slider(
                                value: $appState.terminalFontSize,
                                in: Constants.Terminal.minFontSize...Constants.Terminal.maxFontSize,
                                step: 1
                            )

                            Text("A")
                                .font(.system(size: 18, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        // 实时预览文本（使用当前选中主题的前景色和背景色）
                        Text("ssh user@example.com")
                            .font(.system(size: appState.terminalFontSize, design: .monospaced))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: appState.selectedTheme.backgroundColor))
                            )
                            .foregroundStyle(Color(nsColor: appState.selectedTheme.foregroundColor))
                    }
                } header: {
                    Text("Font")
                        .font(.headline)
                }
            }
            .padding(24)
        }
    }
}

// MARK: - 主题卡片

/// 单个终端主题的预览卡片视图
///
/// 以三部分结构展示主题预览效果：
/// 1. 终端文字预览区 —— 使用主题的前景色和背景色渲染示例命令
/// 2. ANSI 色条 —— 水平展示 8 种基本 ANSI 颜色
/// 3. 主题名称标签
///
/// 支持点击选中、鼠标悬停高亮和缩放动画效果。
/// 使用 `private` 访问级别，仅在本文件内使用。
private struct ThemeCard: View {
    /// 主题数据对象
    let theme: TerminalTheme
    /// 是否为当前选中的主题
    let isSelected: Bool
    /// 点击选中时的回调闭包
    let onSelect: () -> Void

    /// 鼠标是否悬停在卡片上
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            // 终端文字预览区
            VStack(alignment: .leading, spacing: 4) {
                Text("$ ssh root@server")
                    .font(.system(size: 11, design: .monospaced))
                Text("Welcome to Ubuntu 24.04")
                    .font(.system(size: 11, design: .monospaced))
                Text("user@host:~$")
                    .font(.system(size: 11, design: .monospaced))
            }
            .foregroundStyle(Color(nsColor: theme.foregroundColor))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color(nsColor: theme.backgroundColor))

            // ANSI 颜色条（展示 8 种基本颜色）
            HStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { i in
                    let c = theme.ansiColors[i]
                    // 将 16 位颜色值转换为 0.0~1.0 范围
                    Rectangle()
                        .fill(Color(
                            red: Double(c.red) / 65535.0,
                            green: Double(c.green) / 65535.0,
                            blue: Double(c.blue) / 65535.0
                        ))
                }
            }
            .frame(height: 6)

            // 主题名称
            Text(theme.name)
                .font(.system(size: 12, weight: .medium))
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        // 边框：选中时显示强调色粗边框，悬停时显示淡边框
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isSelected ? Color.accentColor : (isHovering ? Color.secondary.opacity(0.3) : Color.clear),
                    lineWidth: isSelected ? 2 : 1
                )
        )
        // 选中时添加阴影光晕效果
        .shadow(color: isSelected ? Color.accentColor.opacity(0.2) : .clear, radius: 4)
        // 悬停时微微放大
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            onSelect()
        }
        // 无障碍支持
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
