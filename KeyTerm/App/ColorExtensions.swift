//
//  ColorExtensions.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

// =============================================================================
// 模块说明：SwiftTerm.Color 扩展 - 8 位 RGB 便捷构造器
//
// SwiftTerm 库原生使用 16 位色深（0-65535）来表示 RGB 通道值，
// 但日常使用中最常见的是 8 位色深（0-255，即 0x00-0xFF）。
// 本扩展提供一个便捷构造器，自动将 8 位值转换为 16 位值，
// 简化终端主题中 ANSI 颜色的定义代码。
//
// 转换公式：16 位值 = 8 位值 * 257
//   例如 0xFF (255) * 257 = 65535 (0xFFFF)
//   例如 0x80 (128) * 257 = 32896 (0x8080)
//   这比简单左移 8 位（<< 8）更精确，因为 257 = 0x101
//
// 关联类型：SwiftTerm.Color, TerminalTheme
// =============================================================================

import SwiftTerm

/// SwiftTerm.Color 的扩展，提供 8 位 RGB 色值的便捷构造器
extension SwiftTerm.Color {
    /// 使用 8 位（0-255）RGB 值创建 SwiftTerm 颜色实例。
    ///
    /// SwiftTerm 内部使用 16 位色深（0-65535），此构造器自动完成
    /// 8 位到 16 位的精确转换（乘以 257）。
    ///
    /// - Parameter red8: 红色通道值，范围 0x00-0xFF（0-255）
    /// - Parameter green8: 绿色通道值，范围 0x00-0xFF（0-255）
    /// - Parameter blue8: 蓝色通道值，范围 0x00-0xFF（0-255）
    convenience init(red8: UInt8, green8: UInt8, blue8: UInt8) {
        // 将 8 位色值 (0-255) 乘以 257 转换为 16 位色值 (0-65535)
        // 257 = 0x101，确保 0xFF 精确映射到 0xFFFF，0x00 映射到 0x0000
        self.init(
            red: UInt16(red8) * 257,
            green: UInt16(green8) * 257,
            blue: UInt16(blue8) * 257
        )
    }
}
