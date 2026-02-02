//
//  AccountSettingsView.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

import AuthenticationServices
import SwiftUI

struct AccountSettingsView: View {
    @State private var authState = AuthState.shared
    @State private var syncEngine = SyncEngine.shared
    @State private var showSignOutConfirm = false
    @State private var showClearLocalConfirm = false
    @State private var showClearCloudConfirm = false
    @State private var isClearing = false

    var body: some View {
        if authState.isLoggedIn {
            loggedInView
        } else {
            loggedOutView
        }
    }

    // MARK: - Logged Out View

    private var loggedOutView: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "icloud")
                .font(.system(size: 44))
                .foregroundStyle(.blue.opacity(0.7))

            Text("iCloud Sync")
                .font(.title3)
                .fontWeight(.semibold)

            Text("Sign in to sync hosts, keys, and snippets across Macs via iCloud.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            SignInWithAppleButton(.signIn, onRequest: { request in
                request.requestedScopes = [.fullName, .email]
            }, onCompletion: { result in
                Task {
                    await authState.handleSignInResult(result)
                }
            })
            .signInWithAppleButtonStyle(.whiteOutline)
            .frame(width: 220, height: 40)
            .padding(.top, 4)

            if authState.isSigningIn {
                ProgressView()
                    .controlSize(.small)
            }

            if let error = authState.signInError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: 320)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Logged In View

    private var loggedInView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Account
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.blue)

                        VStack(alignment: .leading, spacing: 2) {
                            if let name = authState.currentUser?.displayName {
                                Text(name)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            if let email = authState.currentUser?.email {
                                Text(email)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button(role: .destructive) {
                            showSignOutConfirm = true
                        } label: {
                            Text("Sign Out")
                                .font(.system(size: 12))
                        }
                        .controlSize(.small)
                    }
                } header: {
                    Text("Account")
                        .font(.headline)
                }

                Divider()

                // Sync
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        // Status row
                        HStack(spacing: 8) {
                            syncStatusIcon
                            Text(syncStatusText)
                                .font(.system(size: 13))
                            Spacer()
                            if syncEngine.status == .syncing {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }

                        // Info rows
                        HStack {
                            Text("Last Sync")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(lastSyncText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Text("Pending Changes")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(syncEngine.pendingChangeCount)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        if let error = syncEngine.lastError {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                Text(error)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }

                        // Action buttons
                        HStack(spacing: 8) {
                            Button {
                                Task { await syncEngine.fullSync() }
                            } label: {
                                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(syncEngine.status == .syncing)

                            Button {
                                Task { try? await syncEngine.pullAllFromCloud() }
                            } label: {
                                Label("Download from Cloud", systemImage: "icloud.and.arrow.down")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(syncEngine.status == .syncing)
                        }
                    }
                } header: {
                    Text("Sync Status")
                        .font(.headline)
                }

                Divider()

                // Credential Sync
                Section {
                    Toggle(isOn: Binding(
                        get: { KeychainManager.shared.isSyncEnabled },
                        set: { newValue in
                            if newValue {
                                KeychainManager.shared.migrateToSynchronizable()
                            } else {
                                KeychainManager.shared.migrateToLocal()
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("iCloud Keychain Sync")
                                .font(.system(size: 13))
                            Text("Sync SSH passwords and passphrases via iCloud Keychain (end-to-end encrypted)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Credential Sync")
                        .font(.headline)
                }

                Divider()

                // Data Management
                Section {
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Clear Local Data")
                                    .font(.system(size: 13))
                                Text("Delete all local hosts, groups, tags, and snippets")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                showClearLocalConfirm = true
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(isClearing)
                        }

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Clear Cloud Data")
                                    .font(.system(size: 13))
                                Text("Delete all synced data from iCloud, local data is not affected")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                showClearCloudConfirm = true
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 12))
                            }
                            .controlSize(.small)
                            .disabled(isClearing)
                        }

                        if isClearing {
                            HStack {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Processing…")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Data Management")
                        .font(.headline)
                }
            }
            .padding(24)
        }
        .alert("Confirm Clear Local Data", isPresented: $showClearLocalConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task {
                    isClearing = true
                    defer { isClearing = false }
                    try? await syncEngine.clearLocalData()
                }
            }
        } message: {
            Text("This will delete all local hosts, groups, tags, and snippets. This action cannot be undone. Cloud data is not affected.")
        }
        .alert("Confirm Clear Cloud Data", isPresented: $showClearCloudConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task {
                    isClearing = true
                    defer { isClearing = false }
                    try? await syncEngine.clearCloudData()
                }
            }
        } message: {
            Text("This will delete all synced data from iCloud. This action cannot be undone. Local data is not affected.")
        }
        .alert("Confirm Sign Out", isPresented: $showSignOutConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Sign Out", role: .destructive) {
                Task {
                    await authState.signOut()
                }
            }
        } message: {
            Text("Your data will remain on this device but will no longer sync.")
        }
    }

    // MARK: - Helpers

    private var syncStatusIcon: some View {
        Group {
            switch syncEngine.status {
            case .idle:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .syncing:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.blue)
            case .error:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            case .disabled:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 14))
    }

    private var syncStatusText: LocalizedStringKey {
        switch syncEngine.status {
        case .idle: return "Sync Ready"
        case .syncing: return "Syncing…"
        case .error: return "Sync Error"
        case .disabled: return "Sync Disabled"
        }
    }

    private var lastSyncText: String {
        guard let date = syncEngine.lastSyncDate else {
            return String(localized: "Never")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
