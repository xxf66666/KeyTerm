//
//  ColorExtensions.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftTerm

extension SwiftTerm.Color {
    /// Convenience initializer for 8-bit RGB values (0-255)
    convenience init(red8: UInt8, green8: UInt8, blue8: UInt8) {
        // SwiftTerm.Color uses 16-bit values (0-65535)
        // Convert 8-bit (0-255) to 16-bit by multiplying by 257
        self.init(
            red: UInt16(red8) * 257,
            green: UInt16(green8) * 257,
            blue: UInt16(blue8) * 257
        )
    }
}
