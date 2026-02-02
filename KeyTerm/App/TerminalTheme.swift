//
//  TerminalTheme.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// =============================================================================
// 模块说明：终端配色主题定义
//
// 定义终端模拟器的配色方案数据结构，并预置了 10 套经典终端主题。
// 每个主题包含前景色、背景色、光标色、选区色以及 16 色 ANSI 调色板。
//
// ANSI 16 色调色板排列约定（索引 0-15）：
//   索引 0-7：标准色（Normal），依次为：
//     0=Black, 1=Red, 2=Green, 3=Yellow, 4=Blue, 5=Magenta, 6=Cyan, 7=White
//   索引 8-15：高亮色（Bright），依次为：
//     8=Bright Black, 9=Bright Red, 10=Bright Green, 11=Bright Yellow,
//     12=Bright Blue, 13=Bright Magenta, 14=Bright Cyan, 15=Bright White
//
// 关联类型：SwiftTerm.Color, NSColor, ColorExtensions
// 使用方式：通过 AppState.selectedTheme 获取当前主题，在 SwiftTermView 中应用
// =============================================================================

import AppKit
import SwiftTerm

/// 终端配色主题，定义终端模拟器的完整配色方案。
///
/// 包含前景色、背景色、光标色、选区色和 16 色 ANSI 调色板。
/// 遵循 `Identifiable` 以支持 SwiftUI 列表绑定，
/// 遵循 `Hashable` 以支持用作字典键或集合元素（仅基于 `id` 判等）。
struct TerminalTheme: Identifiable, Hashable {
    /// 主题唯一标识符，用于持久化存储和查找
    let id: String
    /// 主题显示名称，用于设置界面展示
    let name: String
    /// 终端前景色（默认文本颜色）
    let foregroundColor: NSColor
    /// 终端背景色
    let backgroundColor: NSColor
    /// 光标颜色
    let cursorColor: NSColor
    /// 文本选区高亮颜色
    let selectionColor: NSColor
    /// 16 色 ANSI 调色板：索引 0-7 为标准色，索引 8-15 为高亮色
    let ansiColors: [SwiftTerm.Color]

    /// 仅基于 id 计算哈希值，用于 Hashable 协议
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// 仅基于 id 判断相等性，用于 Equatable 协议
    static func == (lhs: TerminalTheme, rhs: TerminalTheme) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - 内置主题集合

extension TerminalTheme {
    /// 所有内置主题列表，按展示顺序排列
    static let allThemes: [TerminalTheme] = [
        .basicBlack,
        .solarizedDark,
        .solarizedLight,
        .dracula,
        .nord,
        .monokai,
        .gruvboxDark,
        .oneDark,
        .tomorrowNight,
        .tokyoNight,
    ]

    /// 默认主题 ID，应用首次启动时使用
    static let defaultThemeId = "basicBlack"

    /// 根据主题 ID 查找对应的主题实例，找不到时回退到默认主题。
    ///
    /// - Parameter id: 主题唯一标识符
    /// - Returns: 匹配的主题实例，或默认的 Basic Black 主题
    static func theme(for id: String) -> TerminalTheme {
        allThemes.first { $0.id == id } ?? .basicBlack
    }

    // MARK: - Basic Black（经典黑底白字）

    /// 经典黑底白字主题，使用标准 ANSI 配色方案
    static let basicBlack = TerminalTheme(
        id: "basicBlack",
        name: "Basic Black",
        foregroundColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        backgroundColor: NSColor(red: 0, green: 0, blue: 0, alpha: 1),
        cursorColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        selectionColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.3),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x00, green8: 0x00, blue8: 0x00), // 0: Black   - 黑色
            Color(red8: 0xCC, green8: 0x00, blue8: 0x00), // 1: Red     - 红色
            Color(red8: 0x4E, green8: 0x9A, blue8: 0x06), // 2: Green   - 绿色
            Color(red8: 0xC4, green8: 0xA0, blue8: 0x00), // 3: Yellow  - 黄色
            Color(red8: 0x34, green8: 0x65, blue8: 0xA4), // 4: Blue    - 蓝色
            Color(red8: 0x75, green8: 0x50, blue8: 0x7B), // 5: Magenta - 洋红色
            Color(red8: 0x06, green8: 0x98, blue8: 0x9A), // 6: Cyan    - 青色
            Color(red8: 0xD3, green8: 0xD7, blue8: 0xCF), // 7: White   - 白色
            // 高亮色（索引 8-15）
            Color(red8: 0x55, green8: 0x57, blue8: 0x53), // 8:  Bright Black   - 亮黑（灰色）
            Color(red8: 0xEF, green8: 0x29, blue8: 0x29), // 9:  Bright Red     - 亮红色
            Color(red8: 0x8A, green8: 0xE2, blue8: 0x34), // 10: Bright Green   - 亮绿色
            Color(red8: 0xFC, green8: 0xE9, blue8: 0x4F), // 11: Bright Yellow  - 亮黄色
            Color(red8: 0x72, green8: 0x9F, blue8: 0xCF), // 12: Bright Blue    - 亮蓝色
            Color(red8: 0xAD, green8: 0x7F, blue8: 0xA8), // 13: Bright Magenta - 亮洋红色
            Color(red8: 0x34, green8: 0xE2, blue8: 0xE2), // 14: Bright Cyan    - 亮青色
            Color(red8: 0xEE, green8: 0xEE, blue8: 0xEC), // 15: Bright White   - 亮白色
        ]
    )

    // MARK: - Solarized Dark（暗色日光化主题）

    /// Solarized Dark 主题，Ethan Schoonover 设计的经典低对比度暗色方案
    static let solarizedDark = TerminalTheme(
        id: "solarizedDark",
        name: "Solarized Dark",
        foregroundColor: NSColor(srgbRed: 0x83/255.0, green: 0x94/255.0, blue: 0x96/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x00/255.0, green: 0x2B/255.0, blue: 0x36/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x83/255.0, green: 0x94/255.0, blue: 0x96/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x07/255.0, green: 0x36/255.0, blue: 0x42/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7），Solarized 使用 base 色阶映射
            Color(red8: 0x07, green8: 0x36, blue8: 0x42), // 0: Black   (base02)
            Color(red8: 0xDC, green8: 0x32, blue8: 0x2F), // 1: Red
            Color(red8: 0x85, green8: 0x99, blue8: 0x00), // 2: Green
            Color(red8: 0xB5, green8: 0x89, blue8: 0x00), // 3: Yellow
            Color(red8: 0x26, green8: 0x8B, blue8: 0xD2), // 4: Blue
            Color(red8: 0xD3, green8: 0x36, blue8: 0x82), // 5: Magenta
            Color(red8: 0x2A, green8: 0xA1, blue8: 0x98), // 6: Cyan
            Color(red8: 0xEE, green8: 0xE8, blue8: 0xD5), // 7: White   (base2)
            // 高亮色（索引 8-15），映射到 Solarized 的辅助色阶
            Color(red8: 0x00, green8: 0x2B, blue8: 0x36), // 8:  Bright Black   (base03)
            Color(red8: 0xCB, green8: 0x4B, blue8: 0x16), // 9:  Bright Red     (orange)
            Color(red8: 0x58, green8: 0x6E, blue8: 0x75), // 10: Bright Green   (base01)
            Color(red8: 0x65, green8: 0x7B, blue8: 0x83), // 11: Bright Yellow  (base00)
            Color(red8: 0x83, green8: 0x94, blue8: 0x96), // 12: Bright Blue    (base0)
            Color(red8: 0x6C, green8: 0x71, blue8: 0xC4), // 13: Bright Magenta (violet)
            Color(red8: 0x93, green8: 0xA1, blue8: 0xA1), // 14: Bright Cyan    (base1)
            Color(red8: 0xFD, green8: 0xF6, blue8: 0xE3), // 15: Bright White   (base3)
        ]
    )

    // MARK: - Solarized Light（亮色日光化主题）

    /// Solarized Light 主题，Solarized 配色方案的亮色变体，前景与背景色阶反转
    static let solarizedLight = TerminalTheme(
        id: "solarizedLight",
        name: "Solarized Light",
        foregroundColor: NSColor(srgbRed: 0x65/255.0, green: 0x7B/255.0, blue: 0x83/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0xFD/255.0, green: 0xF6/255.0, blue: 0xE3/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x65/255.0, green: 0x7B/255.0, blue: 0x83/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0xEE/255.0, green: 0xE8/255.0, blue: 0xD5/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7），亮色模式下 base 色阶与暗色模式相反
            Color(red8: 0xEE, green8: 0xE8, blue8: 0xD5), // 0: Black   (base2)
            Color(red8: 0xDC, green8: 0x32, blue8: 0x2F), // 1: Red
            Color(red8: 0x85, green8: 0x99, blue8: 0x00), // 2: Green
            Color(red8: 0xB5, green8: 0x89, blue8: 0x00), // 3: Yellow
            Color(red8: 0x26, green8: 0x8B, blue8: 0xD2), // 4: Blue
            Color(red8: 0xD3, green8: 0x36, blue8: 0x82), // 5: Magenta
            Color(red8: 0x2A, green8: 0xA1, blue8: 0x98), // 6: Cyan
            Color(red8: 0x07, green8: 0x36, blue8: 0x42), // 7: White   (base02)
            // 高亮色（索引 8-15）
            Color(red8: 0xFD, green8: 0xF6, blue8: 0xE3), // 8:  Bright Black   (base3)
            Color(red8: 0xCB, green8: 0x4B, blue8: 0x16), // 9:  Bright Red     (orange)
            Color(red8: 0x93, green8: 0xA1, blue8: 0xA1), // 10: Bright Green   (base1)
            Color(red8: 0x83, green8: 0x94, blue8: 0x96), // 11: Bright Yellow  (base0)
            Color(red8: 0x65, green8: 0x7B, blue8: 0x83), // 12: Bright Blue    (base00)
            Color(red8: 0x6C, green8: 0x71, blue8: 0xC4), // 13: Bright Magenta (violet)
            Color(red8: 0x58, green8: 0x6E, blue8: 0x75), // 14: Bright Cyan    (base01)
            Color(red8: 0x00, green8: 0x2B, blue8: 0x36), // 15: Bright White   (base03)
        ]
    )

    // MARK: - Dracula（吸血鬼暗色主题）

    /// Dracula 主题，流行的高对比度暗色方案，以紫色和粉色为特色
    static let dracula = TerminalTheme(
        id: "dracula",
        name: "Dracula",
        foregroundColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x2A/255.0, blue: 0x36/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x44/255.0, green: 0x47/255.0, blue: 0x5A/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x21, green8: 0x22, blue8: 0x2C), // 0: Black
            Color(red8: 0xFF, green8: 0x55, blue8: 0x55), // 1: Red
            Color(red8: 0x50, green8: 0xFA, blue8: 0x7B), // 2: Green
            Color(red8: 0xF1, green8: 0xFA, blue8: 0x8C), // 3: Yellow
            Color(red8: 0xBD, green8: 0x93, blue8: 0xF9), // 4: Blue    (紫色调)
            Color(red8: 0xFF, green8: 0x79, blue8: 0xC6), // 5: Magenta (粉色调)
            Color(red8: 0x8B, green8: 0xE9, blue8: 0xFD), // 6: Cyan
            Color(red8: 0xF8, green8: 0xF8, blue8: 0xF2), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x62, green8: 0x72, blue8: 0xA4), // 8:  Bright Black
            Color(red8: 0xFF, green8: 0x6E, blue8: 0x6E), // 9:  Bright Red
            Color(red8: 0x69, green8: 0xFF, blue8: 0x94), // 10: Bright Green
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xA5), // 11: Bright Yellow
            Color(red8: 0xD6, green8: 0xAC, blue8: 0xFF), // 12: Bright Blue
            Color(red8: 0xFF, green8: 0x92, blue8: 0xDF), // 13: Bright Magenta
            Color(red8: 0xA4, green8: 0xFF, blue8: 0xFF), // 14: Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // 15: Bright White
        ]
    )

    // MARK: - Nord（北极蓝调暗色主题）

    /// Nord 主题，受北极冰雪启发的冷色调方案，使用 nord 调色板
    static let nord = TerminalTheme(
        id: "nord",
        name: "Nord",
        foregroundColor: NSColor(srgbRed: 0xD8/255.0, green: 0xDE/255.0, blue: 0xE9/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x2E/255.0, green: 0x34/255.0, blue: 0x40/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xD8/255.0, green: 0xDE/255.0, blue: 0xE9/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x43/255.0, green: 0x4C/255.0, blue: 0x5E/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7），括号内为 Nord 调色板编号
            Color(red8: 0x3B, green8: 0x42, blue8: 0x52), // 0: Black   (nord1)
            Color(red8: 0xBF, green8: 0x61, blue8: 0x6A), // 1: Red     (nord11)
            Color(red8: 0xA3, green8: 0xBE, blue8: 0x8C), // 2: Green   (nord14)
            Color(red8: 0xEB, green8: 0xCB, blue8: 0x8B), // 3: Yellow  (nord13)
            Color(red8: 0x81, green8: 0xA1, blue8: 0xC1), // 4: Blue    (nord9)
            Color(red8: 0xB4, green8: 0x8E, blue8: 0xAD), // 5: Magenta (nord15)
            Color(red8: 0x88, green8: 0xC0, blue8: 0xD0), // 6: Cyan    (nord8)
            Color(red8: 0xE5, green8: 0xE9, blue8: 0xF0), // 7: White   (nord5)
            // 高亮色（索引 8-15）
            Color(red8: 0x4C, green8: 0x56, blue8: 0x6A), // 8:  Bright Black   (nord3)
            Color(red8: 0xBF, green8: 0x61, blue8: 0x6A), // 9:  Bright Red
            Color(red8: 0xA3, green8: 0xBE, blue8: 0x8C), // 10: Bright Green
            Color(red8: 0xEB, green8: 0xCB, blue8: 0x8B), // 11: Bright Yellow
            Color(red8: 0x81, green8: 0xA1, blue8: 0xC1), // 12: Bright Blue
            Color(red8: 0xB4, green8: 0x8E, blue8: 0xAD), // 13: Bright Magenta
            Color(red8: 0x8F, green8: 0xBC, blue8: 0xBB), // 14: Bright Cyan    (nord7)
            Color(red8: 0xEC, green8: 0xEF, blue8: 0xF4), // 15: Bright White   (nord6)
        ]
    )

    // MARK: - Monokai（经典编辑器暗色主题）

    /// Monokai 主题，源自 Sublime Text 的经典高饱和度暗色方案
    static let monokai = TerminalTheme(
        id: "monokai",
        name: "Monokai",
        foregroundColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x27/255.0, green: 0x28/255.0, blue: 0x22/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x49/255.0, green: 0x48/255.0, blue: 0x3E/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x27, green8: 0x28, blue8: 0x22), // 0: Black
            Color(red8: 0xF9, green8: 0x26, blue8: 0x72), // 1: Red     (Monokai 粉红)
            Color(red8: 0xA6, green8: 0xE2, blue8: 0x2E), // 2: Green
            Color(red8: 0xF4, green8: 0xBF, blue8: 0x75), // 3: Yellow
            Color(red8: 0x66, green8: 0xD9, blue8: 0xEF), // 4: Blue    (Monokai 青蓝)
            Color(red8: 0xAE, green8: 0x81, blue8: 0xFF), // 5: Magenta (Monokai 紫色)
            Color(red8: 0xA1, green8: 0xEF, blue8: 0xE4), // 6: Cyan
            Color(red8: 0xF8, green8: 0xF8, blue8: 0xF2), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x75, green8: 0x71, blue8: 0x5E), // 8:  Bright Black
            Color(red8: 0xF9, green8: 0x26, blue8: 0x72), // 9:  Bright Red
            Color(red8: 0xA6, green8: 0xE2, blue8: 0x2E), // 10: Bright Green
            Color(red8: 0xF4, green8: 0xBF, blue8: 0x75), // 11: Bright Yellow
            Color(red8: 0x66, green8: 0xD9, blue8: 0xEF), // 12: Bright Blue
            Color(red8: 0xAE, green8: 0x81, blue8: 0xFF), // 13: Bright Magenta
            Color(red8: 0xA1, green8: 0xEF, blue8: 0xE4), // 14: Bright Cyan
            Color(red8: 0xF9, green8: 0xF8, blue8: 0xF5), // 15: Bright White
        ]
    )

    // MARK: - Gruvbox Dark（复古暖色暗色主题）

    /// Gruvbox Dark 主题，温暖的复古风格暗色方案，以棕褐和橙色为特色
    static let gruvboxDark = TerminalTheme(
        id: "gruvboxDark",
        name: "Gruvbox Dark",
        foregroundColor: NSColor(srgbRed: 0xEB/255.0, green: 0xDB/255.0, blue: 0xB2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x28/255.0, blue: 0x28/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xEB/255.0, green: 0xDB/255.0, blue: 0xB2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x50/255.0, green: 0x49/255.0, blue: 0x45/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x28, green8: 0x28, blue8: 0x28), // 0: Black
            Color(red8: 0xCC, green8: 0x24, blue8: 0x1D), // 1: Red
            Color(red8: 0x98, green8: 0x97, blue8: 0x1A), // 2: Green
            Color(red8: 0xD7, green8: 0x99, blue8: 0x21), // 3: Yellow
            Color(red8: 0x45, green8: 0x85, blue8: 0x88), // 4: Blue
            Color(red8: 0xB1, green8: 0x62, blue8: 0x86), // 5: Magenta
            Color(red8: 0x68, green8: 0x9D, blue8: 0x6A), // 6: Cyan
            Color(red8: 0xA8, green8: 0x99, blue8: 0x84), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x92, green8: 0x83, blue8: 0x74), // 8:  Bright Black
            Color(red8: 0xFB, green8: 0x49, blue8: 0x34), // 9:  Bright Red
            Color(red8: 0xB8, green8: 0xBB, blue8: 0x26), // 10: Bright Green
            Color(red8: 0xFA, green8: 0xBD, blue8: 0x2F), // 11: Bright Yellow
            Color(red8: 0x83, green8: 0xA5, blue8: 0x98), // 12: Bright Blue
            Color(red8: 0xD3, green8: 0x86, blue8: 0x9B), // 13: Bright Magenta
            Color(red8: 0x8E, green8: 0xC0, blue8: 0x7C), // 14: Bright Cyan
            Color(red8: 0xEB, green8: 0xDB, blue8: 0xB2), // 15: Bright White
        ]
    )

    // MARK: - One Dark（Atom 编辑器暗色主题）

    /// One Dark 主题，源自 Atom 编辑器的经典暗色方案
    static let oneDark = TerminalTheme(
        id: "oneDark",
        name: "One Dark",
        foregroundColor: NSColor(srgbRed: 0xAB/255.0, green: 0xB2/255.0, blue: 0xBF/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x2C/255.0, blue: 0x34/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x52, green: 0x8B, blue: 0xFF, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x3E/255.0, green: 0x44/255.0, blue: 0x51/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x28, green8: 0x2C, blue8: 0x34), // 0: Black
            Color(red8: 0xE0, green8: 0x6C, blue8: 0x75), // 1: Red
            Color(red8: 0x98, green8: 0xC3, blue8: 0x79), // 2: Green
            Color(red8: 0xE5, green8: 0xC0, blue8: 0x7B), // 3: Yellow
            Color(red8: 0x61, green8: 0xAF, blue8: 0xEF), // 4: Blue
            Color(red8: 0xC6, green8: 0x78, blue8: 0xDD), // 5: Magenta
            Color(red8: 0x56, green8: 0xB6, blue8: 0xC2), // 6: Cyan
            Color(red8: 0xAB, green8: 0xB2, blue8: 0xBF), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x54, green8: 0x5E, blue8: 0x6E), // 8:  Bright Black
            Color(red8: 0xE0, green8: 0x6C, blue8: 0x75), // 9:  Bright Red
            Color(red8: 0x98, green8: 0xC3, blue8: 0x79), // 10: Bright Green
            Color(red8: 0xE5, green8: 0xC0, blue8: 0x7B), // 11: Bright Yellow
            Color(red8: 0x61, green8: 0xAF, blue8: 0xEF), // 12: Bright Blue
            Color(red8: 0xC6, green8: 0x78, blue8: 0xDD), // 13: Bright Magenta
            Color(red8: 0x56, green8: 0xB6, blue8: 0xC2), // 14: Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // 15: Bright White
        ]
    )

    // MARK: - Tomorrow Night（明日之夜暗色主题）

    /// Tomorrow Night 主题，Chris Kempson 设计的柔和暗色方案
    static let tomorrowNight = TerminalTheme(
        id: "tomorrowNight",
        name: "Tomorrow Night",
        foregroundColor: NSColor(srgbRed: 0xC5/255.0, green: 0xC8/255.0, blue: 0xC6/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x1D/255.0, green: 0x1F/255.0, blue: 0x21/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xC5/255.0, green: 0xC8/255.0, blue: 0xC6/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x37/255.0, green: 0x3B/255.0, blue: 0x41/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x1D, green8: 0x1F, blue8: 0x21), // 0: Black
            Color(red8: 0xCC, green8: 0x66, blue8: 0x66), // 1: Red
            Color(red8: 0xB5, green8: 0xBD, blue8: 0x68), // 2: Green
            Color(red8: 0xF0, green8: 0xC6, blue8: 0x74), // 3: Yellow
            Color(red8: 0x81, green8: 0xA2, blue8: 0xBE), // 4: Blue
            Color(red8: 0xB2, green8: 0x94, blue8: 0xBB), // 5: Magenta
            Color(red8: 0x8A, green8: 0xBE, blue8: 0xB7), // 6: Cyan
            Color(red8: 0xC5, green8: 0xC8, blue8: 0xC6), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x96, green8: 0x98, blue8: 0x96), // 8:  Bright Black
            Color(red8: 0xCC, green8: 0x66, blue8: 0x66), // 9:  Bright Red
            Color(red8: 0xB5, green8: 0xBD, blue8: 0x68), // 10: Bright Green
            Color(red8: 0xF0, green8: 0xC6, blue8: 0x74), // 11: Bright Yellow
            Color(red8: 0x81, green8: 0xA2, blue8: 0xBE), // 12: Bright Blue
            Color(red8: 0xB2, green8: 0x94, blue8: 0xBB), // 13: Bright Magenta
            Color(red8: 0x8A, green8: 0xBE, blue8: 0xB7), // 14: Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // 15: Bright White
        ]
    )

    // MARK: - Tokyo Night（东京夜色暗色主题）

    /// Tokyo Night 主题，受东京夜景启发的冷色调方案，蓝紫色为主色
    static let tokyoNight = TerminalTheme(
        id: "tokyoNight",
        name: "Tokyo Night",
        foregroundColor: NSColor(srgbRed: 0xA9/255.0, green: 0xB1/255.0, blue: 0xD6/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x1A/255.0, green: 0x1B/255.0, blue: 0x26/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xC0/255.0, green: 0xCA/255.0, blue: 0xF5/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x28/255.0, green: 0x2E/255.0, blue: 0x44/255.0, alpha: 1),
        ansiColors: [
            // 标准色（索引 0-7）
            Color(red8: 0x15, green8: 0x16, blue8: 0x1E), // 0: Black
            Color(red8: 0xF7, green8: 0x76, blue8: 0x8E), // 1: Red
            Color(red8: 0x9E, green8: 0xCE, blue8: 0x6A), // 2: Green
            Color(red8: 0xE0, green8: 0xAF, blue8: 0x68), // 3: Yellow
            Color(red8: 0x7A, green8: 0xA2, blue8: 0xF7), // 4: Blue
            Color(red8: 0xBB, green8: 0x9A, blue8: 0xF7), // 5: Magenta (紫色调)
            Color(red8: 0x7D, green8: 0xCF, blue8: 0xFF), // 6: Cyan
            Color(red8: 0xA9, green8: 0xB1, blue8: 0xD6), // 7: White
            // 高亮色（索引 8-15）
            Color(red8: 0x41, green8: 0x48, blue8: 0x68), // 8:  Bright Black
            Color(red8: 0xF7, green8: 0x76, blue8: 0x8E), // 9:  Bright Red
            Color(red8: 0x9E, green8: 0xCE, blue8: 0x6A), // 10: Bright Green
            Color(red8: 0xE0, green8: 0xAF, blue8: 0x68), // 11: Bright Yellow
            Color(red8: 0x7A, green8: 0xA2, blue8: 0xF7), // 12: Bright Blue
            Color(red8: 0xBB, green8: 0x9A, blue8: 0xF7), // 13: Bright Magenta
            Color(red8: 0x7D, green8: 0xCF, blue8: 0xFF), // 14: Bright Cyan
            Color(red8: 0xC0, green8: 0xCA, blue8: 0xF5), // 15: Bright White
        ]
    )
}
