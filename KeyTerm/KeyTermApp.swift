//
//  KeyTermApp.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

@main
struct KeyTermApp: App {
    @State private var appState = AppState.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .applyLocale(appState.appLocale)
        }
        .defaultSize(width: 1280, height: 820)

        Settings {
            SettingsView()
                .applyLocale(appState.appLocale)
        }
    }
}

// MARK: - Locale Modifier

private struct LocaleModifier: ViewModifier {
    let locale: Locale?

    func body(content: Content) -> some View {
        if let locale {
            content.environment(\.locale, locale)
        } else {
            content
        }
    }
}

extension View {
    func applyLocale(_ locale: Locale?) -> some View {
        modifier(LocaleModifier(locale: locale))
    }
}
