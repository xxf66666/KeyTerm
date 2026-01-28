//
//  TerminalTheme.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import AppKit
import SwiftTerm

struct TerminalTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let foregroundColor: NSColor
    let backgroundColor: NSColor
    let cursorColor: NSColor
    let selectionColor: NSColor
    /// 16 ANSI colors: 0-7 normal, 8-15 bright
    let ansiColors: [SwiftTerm.Color]

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: TerminalTheme, rhs: TerminalTheme) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Built-in Themes

extension TerminalTheme {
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

    static let defaultThemeId = "basicBlack"

    static func theme(for id: String) -> TerminalTheme {
        allThemes.first { $0.id == id } ?? .basicBlack
    }

    // MARK: - Basic Black

    static let basicBlack = TerminalTheme(
        id: "basicBlack",
        name: "Basic Black",
        foregroundColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        backgroundColor: NSColor(red: 0, green: 0, blue: 0, alpha: 1),
        cursorColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        selectionColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.3),
        ansiColors: [
            // Normal colors (0-7)
            Color(red8: 0x00, green8: 0x00, blue8: 0x00), // Black
            Color(red8: 0xCC, green8: 0x00, blue8: 0x00), // Red
            Color(red8: 0x4E, green8: 0x9A, blue8: 0x06), // Green
            Color(red8: 0xC4, green8: 0xA0, blue8: 0x00), // Yellow
            Color(red8: 0x34, green8: 0x65, blue8: 0xA4), // Blue
            Color(red8: 0x75, green8: 0x50, blue8: 0x7B), // Magenta
            Color(red8: 0x06, green8: 0x98, blue8: 0x9A), // Cyan
            Color(red8: 0xD3, green8: 0xD7, blue8: 0xCF), // White
            // Bright colors (8-15)
            Color(red8: 0x55, green8: 0x57, blue8: 0x53), // Bright Black
            Color(red8: 0xEF, green8: 0x29, blue8: 0x29), // Bright Red
            Color(red8: 0x8A, green8: 0xE2, blue8: 0x34), // Bright Green
            Color(red8: 0xFC, green8: 0xE9, blue8: 0x4F), // Bright Yellow
            Color(red8: 0x72, green8: 0x9F, blue8: 0xCF), // Bright Blue
            Color(red8: 0xAD, green8: 0x7F, blue8: 0xA8), // Bright Magenta
            Color(red8: 0x34, green8: 0xE2, blue8: 0xE2), // Bright Cyan
            Color(red8: 0xEE, green8: 0xEE, blue8: 0xEC), // Bright White
        ]
    )

    // MARK: - Solarized Dark

    static let solarizedDark = TerminalTheme(
        id: "solarizedDark",
        name: "Solarized Dark",
        foregroundColor: NSColor(srgbRed: 0x83/255.0, green: 0x94/255.0, blue: 0x96/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x00/255.0, green: 0x2B/255.0, blue: 0x36/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x83/255.0, green: 0x94/255.0, blue: 0x96/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x07/255.0, green: 0x36/255.0, blue: 0x42/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x07, green8: 0x36, blue8: 0x42), // Black (base02)
            Color(red8: 0xDC, green8: 0x32, blue8: 0x2F), // Red
            Color(red8: 0x85, green8: 0x99, blue8: 0x00), // Green
            Color(red8: 0xB5, green8: 0x89, blue8: 0x00), // Yellow
            Color(red8: 0x26, green8: 0x8B, blue8: 0xD2), // Blue
            Color(red8: 0xD3, green8: 0x36, blue8: 0x82), // Magenta
            Color(red8: 0x2A, green8: 0xA1, blue8: 0x98), // Cyan
            Color(red8: 0xEE, green8: 0xE8, blue8: 0xD5), // White (base2)
            Color(red8: 0x00, green8: 0x2B, blue8: 0x36), // Bright Black (base03)
            Color(red8: 0xCB, green8: 0x4B, blue8: 0x16), // Bright Red (orange)
            Color(red8: 0x58, green8: 0x6E, blue8: 0x75), // Bright Green (base01)
            Color(red8: 0x65, green8: 0x7B, blue8: 0x83), // Bright Yellow (base00)
            Color(red8: 0x83, green8: 0x94, blue8: 0x96), // Bright Blue (base0)
            Color(red8: 0x6C, green8: 0x71, blue8: 0xC4), // Bright Magenta (violet)
            Color(red8: 0x93, green8: 0xA1, blue8: 0xA1), // Bright Cyan (base1)
            Color(red8: 0xFD, green8: 0xF6, blue8: 0xE3), // Bright White (base3)
        ]
    )

    // MARK: - Solarized Light

    static let solarizedLight = TerminalTheme(
        id: "solarizedLight",
        name: "Solarized Light",
        foregroundColor: NSColor(srgbRed: 0x65/255.0, green: 0x7B/255.0, blue: 0x83/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0xFD/255.0, green: 0xF6/255.0, blue: 0xE3/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x65/255.0, green: 0x7B/255.0, blue: 0x83/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0xEE/255.0, green: 0xE8/255.0, blue: 0xD5/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0xEE, green8: 0xE8, blue8: 0xD5), // Black (base2)
            Color(red8: 0xDC, green8: 0x32, blue8: 0x2F), // Red
            Color(red8: 0x85, green8: 0x99, blue8: 0x00), // Green
            Color(red8: 0xB5, green8: 0x89, blue8: 0x00), // Yellow
            Color(red8: 0x26, green8: 0x8B, blue8: 0xD2), // Blue
            Color(red8: 0xD3, green8: 0x36, blue8: 0x82), // Magenta
            Color(red8: 0x2A, green8: 0xA1, blue8: 0x98), // Cyan
            Color(red8: 0x07, green8: 0x36, blue8: 0x42), // White (base02)
            Color(red8: 0xFD, green8: 0xF6, blue8: 0xE3), // Bright Black (base3)
            Color(red8: 0xCB, green8: 0x4B, blue8: 0x16), // Bright Red (orange)
            Color(red8: 0x93, green8: 0xA1, blue8: 0xA1), // Bright Green (base1)
            Color(red8: 0x83, green8: 0x94, blue8: 0x96), // Bright Yellow (base0)
            Color(red8: 0x65, green8: 0x7B, blue8: 0x83), // Bright Blue (base00)
            Color(red8: 0x6C, green8: 0x71, blue8: 0xC4), // Bright Magenta (violet)
            Color(red8: 0x58, green8: 0x6E, blue8: 0x75), // Bright Cyan (base01)
            Color(red8: 0x00, green8: 0x2B, blue8: 0x36), // Bright White (base03)
        ]
    )

    // MARK: - Dracula

    static let dracula = TerminalTheme(
        id: "dracula",
        name: "Dracula",
        foregroundColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x2A/255.0, blue: 0x36/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x44/255.0, green: 0x47/255.0, blue: 0x5A/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x21, green8: 0x22, blue8: 0x2C), // Black
            Color(red8: 0xFF, green8: 0x55, blue8: 0x55), // Red
            Color(red8: 0x50, green8: 0xFA, blue8: 0x7B), // Green
            Color(red8: 0xF1, green8: 0xFA, blue8: 0x8C), // Yellow
            Color(red8: 0xBD, green8: 0x93, blue8: 0xF9), // Blue
            Color(red8: 0xFF, green8: 0x79, blue8: 0xC6), // Magenta
            Color(red8: 0x8B, green8: 0xE9, blue8: 0xFD), // Cyan
            Color(red8: 0xF8, green8: 0xF8, blue8: 0xF2), // White
            Color(red8: 0x62, green8: 0x72, blue8: 0xA4), // Bright Black
            Color(red8: 0xFF, green8: 0x6E, blue8: 0x6E), // Bright Red
            Color(red8: 0x69, green8: 0xFF, blue8: 0x94), // Bright Green
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xA5), // Bright Yellow
            Color(red8: 0xD6, green8: 0xAC, blue8: 0xFF), // Bright Blue
            Color(red8: 0xFF, green8: 0x92, blue8: 0xDF), // Bright Magenta
            Color(red8: 0xA4, green8: 0xFF, blue8: 0xFF), // Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // Bright White
        ]
    )

    // MARK: - Nord

    static let nord = TerminalTheme(
        id: "nord",
        name: "Nord",
        foregroundColor: NSColor(srgbRed: 0xD8/255.0, green: 0xDE/255.0, blue: 0xE9/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x2E/255.0, green: 0x34/255.0, blue: 0x40/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xD8/255.0, green: 0xDE/255.0, blue: 0xE9/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x43/255.0, green: 0x4C/255.0, blue: 0x5E/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x3B, green8: 0x42, blue8: 0x52), // Black (nord1)
            Color(red8: 0xBF, green8: 0x61, blue8: 0x6A), // Red (nord11)
            Color(red8: 0xA3, green8: 0xBE, blue8: 0x8C), // Green (nord14)
            Color(red8: 0xEB, green8: 0xCB, blue8: 0x8B), // Yellow (nord13)
            Color(red8: 0x81, green8: 0xA1, blue8: 0xC1), // Blue (nord9)
            Color(red8: 0xB4, green8: 0x8E, blue8: 0xAD), // Magenta (nord15)
            Color(red8: 0x88, green8: 0xC0, blue8: 0xD0), // Cyan (nord8)
            Color(red8: 0xE5, green8: 0xE9, blue8: 0xF0), // White (nord5)
            Color(red8: 0x4C, green8: 0x56, blue8: 0x6A), // Bright Black (nord3)
            Color(red8: 0xBF, green8: 0x61, blue8: 0x6A), // Bright Red
            Color(red8: 0xA3, green8: 0xBE, blue8: 0x8C), // Bright Green
            Color(red8: 0xEB, green8: 0xCB, blue8: 0x8B), // Bright Yellow
            Color(red8: 0x81, green8: 0xA1, blue8: 0xC1), // Bright Blue
            Color(red8: 0xB4, green8: 0x8E, blue8: 0xAD), // Bright Magenta
            Color(red8: 0x8F, green8: 0xBC, blue8: 0xBB), // Bright Cyan (nord7)
            Color(red8: 0xEC, green8: 0xEF, blue8: 0xF4), // Bright White (nord6)
        ]
    )

    // MARK: - Monokai

    static let monokai = TerminalTheme(
        id: "monokai",
        name: "Monokai",
        foregroundColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x27/255.0, green: 0x28/255.0, blue: 0x22/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xF8/255.0, green: 0xF8/255.0, blue: 0xF2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x49/255.0, green: 0x48/255.0, blue: 0x3E/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x27, green8: 0x28, blue8: 0x22), // Black
            Color(red8: 0xF9, green8: 0x26, blue8: 0x72), // Red
            Color(red8: 0xA6, green8: 0xE2, blue8: 0x2E), // Green
            Color(red8: 0xF4, green8: 0xBF, blue8: 0x75), // Yellow
            Color(red8: 0x66, green8: 0xD9, blue8: 0xEF), // Blue
            Color(red8: 0xAE, green8: 0x81, blue8: 0xFF), // Magenta
            Color(red8: 0xA1, green8: 0xEF, blue8: 0xE4), // Cyan
            Color(red8: 0xF8, green8: 0xF8, blue8: 0xF2), // White
            Color(red8: 0x75, green8: 0x71, blue8: 0x5E), // Bright Black
            Color(red8: 0xF9, green8: 0x26, blue8: 0x72), // Bright Red
            Color(red8: 0xA6, green8: 0xE2, blue8: 0x2E), // Bright Green
            Color(red8: 0xF4, green8: 0xBF, blue8: 0x75), // Bright Yellow
            Color(red8: 0x66, green8: 0xD9, blue8: 0xEF), // Bright Blue
            Color(red8: 0xAE, green8: 0x81, blue8: 0xFF), // Bright Magenta
            Color(red8: 0xA1, green8: 0xEF, blue8: 0xE4), // Bright Cyan
            Color(red8: 0xF9, green8: 0xF8, blue8: 0xF5), // Bright White
        ]
    )

    // MARK: - Gruvbox Dark

    static let gruvboxDark = TerminalTheme(
        id: "gruvboxDark",
        name: "Gruvbox Dark",
        foregroundColor: NSColor(srgbRed: 0xEB/255.0, green: 0xDB/255.0, blue: 0xB2/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x28/255.0, blue: 0x28/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xEB/255.0, green: 0xDB/255.0, blue: 0xB2/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x50/255.0, green: 0x49/255.0, blue: 0x45/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x28, green8: 0x28, blue8: 0x28), // Black
            Color(red8: 0xCC, green8: 0x24, blue8: 0x1D), // Red
            Color(red8: 0x98, green8: 0x97, blue8: 0x1A), // Green
            Color(red8: 0xD7, green8: 0x99, blue8: 0x21), // Yellow
            Color(red8: 0x45, green8: 0x85, blue8: 0x88), // Blue
            Color(red8: 0xB1, green8: 0x62, blue8: 0x86), // Magenta
            Color(red8: 0x68, green8: 0x9D, blue8: 0x6A), // Cyan
            Color(red8: 0xA8, green8: 0x99, blue8: 0x84), // White
            Color(red8: 0x92, green8: 0x83, blue8: 0x74), // Bright Black
            Color(red8: 0xFB, green8: 0x49, blue8: 0x34), // Bright Red
            Color(red8: 0xB8, green8: 0xBB, blue8: 0x26), // Bright Green
            Color(red8: 0xFA, green8: 0xBD, blue8: 0x2F), // Bright Yellow
            Color(red8: 0x83, green8: 0xA5, blue8: 0x98), // Bright Blue
            Color(red8: 0xD3, green8: 0x86, blue8: 0x9B), // Bright Magenta
            Color(red8: 0x8E, green8: 0xC0, blue8: 0x7C), // Bright Cyan
            Color(red8: 0xEB, green8: 0xDB, blue8: 0xB2), // Bright White
        ]
    )

    // MARK: - One Dark

    static let oneDark = TerminalTheme(
        id: "oneDark",
        name: "One Dark",
        foregroundColor: NSColor(srgbRed: 0xAB/255.0, green: 0xB2/255.0, blue: 0xBF/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x28/255.0, green: 0x2C/255.0, blue: 0x34/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0x52, green: 0x8B, blue: 0xFF, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x3E/255.0, green: 0x44/255.0, blue: 0x51/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x28, green8: 0x2C, blue8: 0x34), // Black
            Color(red8: 0xE0, green8: 0x6C, blue8: 0x75), // Red
            Color(red8: 0x98, green8: 0xC3, blue8: 0x79), // Green
            Color(red8: 0xE5, green8: 0xC0, blue8: 0x7B), // Yellow
            Color(red8: 0x61, green8: 0xAF, blue8: 0xEF), // Blue
            Color(red8: 0xC6, green8: 0x78, blue8: 0xDD), // Magenta
            Color(red8: 0x56, green8: 0xB6, blue8: 0xC2), // Cyan
            Color(red8: 0xAB, green8: 0xB2, blue8: 0xBF), // White
            Color(red8: 0x54, green8: 0x5E, blue8: 0x6E), // Bright Black
            Color(red8: 0xE0, green8: 0x6C, blue8: 0x75), // Bright Red
            Color(red8: 0x98, green8: 0xC3, blue8: 0x79), // Bright Green
            Color(red8: 0xE5, green8: 0xC0, blue8: 0x7B), // Bright Yellow
            Color(red8: 0x61, green8: 0xAF, blue8: 0xEF), // Bright Blue
            Color(red8: 0xC6, green8: 0x78, blue8: 0xDD), // Bright Magenta
            Color(red8: 0x56, green8: 0xB6, blue8: 0xC2), // Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // Bright White
        ]
    )

    // MARK: - Tomorrow Night

    static let tomorrowNight = TerminalTheme(
        id: "tomorrowNight",
        name: "Tomorrow Night",
        foregroundColor: NSColor(srgbRed: 0xC5/255.0, green: 0xC8/255.0, blue: 0xC6/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x1D/255.0, green: 0x1F/255.0, blue: 0x21/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xC5/255.0, green: 0xC8/255.0, blue: 0xC6/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x37/255.0, green: 0x3B/255.0, blue: 0x41/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x1D, green8: 0x1F, blue8: 0x21), // Black
            Color(red8: 0xCC, green8: 0x66, blue8: 0x66), // Red
            Color(red8: 0xB5, green8: 0xBD, blue8: 0x68), // Green
            Color(red8: 0xF0, green8: 0xC6, blue8: 0x74), // Yellow
            Color(red8: 0x81, green8: 0xA2, blue8: 0xBE), // Blue
            Color(red8: 0xB2, green8: 0x94, blue8: 0xBB), // Magenta
            Color(red8: 0x8A, green8: 0xBE, blue8: 0xB7), // Cyan
            Color(red8: 0xC5, green8: 0xC8, blue8: 0xC6), // White
            Color(red8: 0x96, green8: 0x98, blue8: 0x96), // Bright Black
            Color(red8: 0xCC, green8: 0x66, blue8: 0x66), // Bright Red
            Color(red8: 0xB5, green8: 0xBD, blue8: 0x68), // Bright Green
            Color(red8: 0xF0, green8: 0xC6, blue8: 0x74), // Bright Yellow
            Color(red8: 0x81, green8: 0xA2, blue8: 0xBE), // Bright Blue
            Color(red8: 0xB2, green8: 0x94, blue8: 0xBB), // Bright Magenta
            Color(red8: 0x8A, green8: 0xBE, blue8: 0xB7), // Bright Cyan
            Color(red8: 0xFF, green8: 0xFF, blue8: 0xFF), // Bright White
        ]
    )

    // MARK: - Tokyo Night

    static let tokyoNight = TerminalTheme(
        id: "tokyoNight",
        name: "Tokyo Night",
        foregroundColor: NSColor(srgbRed: 0xA9/255.0, green: 0xB1/255.0, blue: 0xD6/255.0, alpha: 1),
        backgroundColor: NSColor(srgbRed: 0x1A/255.0, green: 0x1B/255.0, blue: 0x26/255.0, alpha: 1),
        cursorColor: NSColor(srgbRed: 0xC0/255.0, green: 0xCA/255.0, blue: 0xF5/255.0, alpha: 1),
        selectionColor: NSColor(srgbRed: 0x28/255.0, green: 0x2E/255.0, blue: 0x44/255.0, alpha: 1),
        ansiColors: [
            Color(red8: 0x15, green8: 0x16, blue8: 0x1E), // Black
            Color(red8: 0xF7, green8: 0x76, blue8: 0x8E), // Red
            Color(red8: 0x9E, green8: 0xCE, blue8: 0x6A), // Green
            Color(red8: 0xE0, green8: 0xAF, blue8: 0x68), // Yellow
            Color(red8: 0x7A, green8: 0xA2, blue8: 0xF7), // Blue
            Color(red8: 0xBB, green8: 0x9A, blue8: 0xF7), // Magenta
            Color(red8: 0x7D, green8: 0xCF, blue8: 0xFF), // Cyan
            Color(red8: 0xA9, green8: 0xB1, blue8: 0xD6), // White
            Color(red8: 0x41, green8: 0x48, blue8: 0x68), // Bright Black
            Color(red8: 0xF7, green8: 0x76, blue8: 0x8E), // Bright Red
            Color(red8: 0x9E, green8: 0xCE, blue8: 0x6A), // Bright Green
            Color(red8: 0xE0, green8: 0xAF, blue8: 0x68), // Bright Yellow
            Color(red8: 0x7A, green8: 0xA2, blue8: 0xF7), // Bright Blue
            Color(red8: 0xBB, green8: 0x9A, blue8: 0xF7), // Bright Magenta
            Color(red8: 0x7D, green8: 0xCF, blue8: 0xFF), // Bright Cyan
            Color(red8: 0xC0, green8: 0xCA, blue8: 0xF5), // Bright White
        ]
    )
}
