//
//  ThemePickerView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI
import SwiftTerm

struct ThemePickerView: View {
    @State private var appState = AppState.shared

    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Language
                Section {
                    Picker(String(localized: "Language"), selection: $appState.appLanguage) {
                        Text(String(localized: "System Default")).tag("system")
                        Text("English").tag("en")
                        Text("简体中文").tag("zh-Hans")
                    }
                    .pickerStyle(.radioGroup)
                } header: {
                    Text(String(localized: "Language"))
                        .font(.headline)
                }

                Divider()

                // Theme grid
                Section {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(TerminalTheme.allThemes) { theme in
                            ThemeCard(
                                theme: theme,
                                isSelected: appState.selectedThemeId == theme.id
                            ) {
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

                // Font size
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Font Size")
                            Spacer()
                            Text("\(Int(appState.terminalFontSize)) pt")
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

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

                        // Preview text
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

// MARK: - Theme Card

private struct ThemeCard: View {
    let theme: TerminalTheme
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            // Terminal preview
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

            // ANSI color strip
            HStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { i in
                    let c = theme.ansiColors[i]
                    Rectangle()
                        .fill(Color(
                            red: Double(c.red) / 65535.0,
                            green: Double(c.green) / 65535.0,
                            blue: Double(c.blue) / 65535.0
                        ))
                }
            }
            .frame(height: 6)

            // Theme name
            Text(theme.name)
                .font(.system(size: 12, weight: .medium))
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isSelected ? Color.accentColor : (isHovering ? Color.secondary.opacity(0.3) : Color.clear),
                    lineWidth: isSelected ? 2 : 1
                )
        )
        .shadow(color: isSelected ? Color.accentColor.opacity(0.2) : .clear, radius: 4)
        .scaleEffect(isHovering ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            onSelect()
        }
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
