//
//  KeyTermApp.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI

@main
struct KeyTermApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var appState = AppState.shared

    init() {
        // Apply language before any views load so Bundle resolves strings correctly
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
        AppState.applyProcessLanguage(lang)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .applyLocale(appState.appLocale)
                .task {
                    await initializeSync()
                }
        }
        .defaultSize(width: 1280, height: 820)

        Settings {
            SettingsView()
                .applyLocale(appState.appLocale)
        }
    }

    private func initializeSync() async {
        // Restore auth session
        await AuthState.shared.restoreSession()

        // If logged in, start sync and register for push notifications
        if AuthState.shared.isLoggedIn {
            await SyncEngine.shared.enable()
            NSApplication.shared.registerForRemoteNotifications()
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // CloudKit handles token registration automatically
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[KeyTerm] Failed to register for remote notifications: \(error)")
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        // Trigger pull when receiving a CloudKit push notification
        Task { @MainActor in
            await SyncEngine.shared.handleRemoteNotification()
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
