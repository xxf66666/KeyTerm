//
//  ContentView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI
import Combine

struct ContentView: View {
    @State private var appState = AppState.shared
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var showHostEditor = false

    /// Whether to show a detail overlay (keys, snippets, recordings, sftp) instead of terminal
    private var showDetailOverlay: Bool {
        switch appState.selectedSidebarSection {
        case .keys, .snippets, .recordings, .sftp:
            return true
        default:
            return false
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Sidebar
            SidebarView()
                .navigationSplitViewColumnWidth(
                    min: Constants.UI.sidebarMinWidth,
                    ideal: Constants.UI.sidebarIdealWidth,
                    max: Constants.UI.sidebarMaxWidth
                )
        } content: {
            // Content based on sidebar selection
            switch appState.selectedSidebarSection {
            case .keys:
                IdentityListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .snippets:
                SnippetListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .recordings:
                RecordingListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            case .sftp:
                SFTPListView()
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            default:
                HostListView(section: appState.selectedSidebarSection)
                    .navigationSplitViewColumnWidth(min: Constants.UI.contentMinWidth, ideal: Constants.UI.contentIdealWidth, max: Constants.UI.contentMaxWidth)
            }
        } detail: {
            // Detail: show key/snippet detail when in management mode, otherwise terminal
            ZStack {
                TerminalContainerView(onAddHost: { showHostEditor = true })
                    .opacity(showDetailOverlay ? 0 : 1)
                    .allowsHitTesting(!showDetailOverlay)

                if appState.selectedSidebarSection == .keys {
                    if let identityId = appState.selectedIdentityId {
                        IdentityDetailView(
                            identityId: identityId,
                            onDelete: {
                                appState.selectedIdentityId = nil
                                NotificationCenter.default.post(name: .identitiesDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        IdentityEmptyDetailView()
                    }
                }

                if appState.selectedSidebarSection == .snippets {
                    if let snippetId = appState.selectedSnippetId {
                        SnippetDetailView(
                            snippetId: snippetId,
                            onDelete: {
                                appState.selectedSnippetId = nil
                                NotificationCenter.default.post(name: .snippetsDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        SnippetEmptyDetailView()
                    }
                }

                if appState.selectedSidebarSection == .recordings {
                    if let recordingId = appState.selectedRecordingId {
                        RecordingDetailView(
                            recordingId: recordingId,
                            onDelete: {
                                appState.selectedRecordingId = nil
                                NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
                            }
                        )
                        .transition(.opacity)
                    } else {
                        RecordingEmptyDetailView()
                    }
                }

                if appState.selectedSidebarSection == .sftp {
                    SFTPSessionView()
                }
            }
            .animation(.easeInOut(duration: 0.2), value: appState.selectedSidebarSection)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedIdentityId)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedSnippetId)
            .animation(.easeInOut(duration: 0.2), value: appState.selectedRecordingId)
        }
        .frame(minWidth: Constants.UI.windowMinWidth, minHeight: Constants.UI.windowMinHeight)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            guard newWidth > 0 else { return }
            let target: NavigationSplitViewVisibility =
                newWidth < Constants.UI.sidebarAutoCollapseWidth ? .doubleColumn : .all
            if columnVisibility != target {
                withAnimation(.easeInOut(duration: 0.25)) {
                    columnVisibility = target
                }
            }
        }
        .onChange(of: appState.sessions.count) { oldCount, newCount in
            if newCount > oldCount {
                withAnimation(.easeInOut(duration: 0.25)) {
                    columnVisibility = .doubleColumn
                }
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showHostEditor = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add Host (⌘N)")
                .keyboardShortcut("n", modifiers: [.command])
            }
        }
        .sheet(isPresented: $showHostEditor) {
            HostEditorView(host: nil) { savedHost in
                if let host = savedHost {
                    try? HostRepository.shared.save(host)
                    _ = appState.createSessionIfValid(for: host)
                }
            }
        }
        .sheet(isPresented: $appState.showPasswordInput) {
            if let session = appState.currentSession {
                PasswordInputSheet(session: session)
            }
        }
        .alert("Host Key Verification", isPresented: $appState.showHostKeyConfirm) {
            Button("Trust", role: .none) {
                appState.currentSession?.sendHostKeyResponse(accept: true)
            }
            Button("Cancel", role: .cancel) {
                appState.currentSession?.sendHostKeyResponse(accept: false)
            }
        } message: {
            if case .waitingForHostKeyConfirm(let fingerprint) = appState.currentSession?.state {
                Text("The authenticity of host '\(appState.currentSession?.host.hostname ?? "")' can't be established.\n\nFingerprint: \(fingerprint ?? "Unknown")\n\nAre you sure you want to continue connecting?")
            } else {
                Text("Do you trust this host?")
            }
        }
        .alert("⚠️ Host Key Changed", isPresented: $appState.showHostKeyChangedAlert) {
            Button("Fix & Reconnect", role: .destructive) {
                appState.fixHostKeyAndReconnect()
            }
            Button("Cancel", role: .cancel) {
                appState.dismissHostKeyChangedAlert()
            }
        } message: {
            let hostname = appState.hostKeyChangedHost?.hostname ?? "unknown"
            Text("The host key for '\(hostname)' has changed.\n\nThis could mean:\n• The server was reinstalled\n• The SSH key was regenerated\n• Possible security issue\n\nClick 'Fix & Reconnect' to remove the old key and try again.")
        }
        .alert("🔐 Private Key Permission Error", isPresented: $appState.showUnprotectedKeyAlert) {
            Button("Import & Reconnect", role: .destructive) {
                appState.fixUnprotectedKeyAndReconnect()
            }
            Button("Cancel", role: .cancel) {
                appState.dismissUnprotectedKeyAlert()
            }
        } message: {
            let keyPath = appState.unprotectedKeyPath ?? "unknown"
            Text("The private key '\(keyPath)' has insecure permissions.\n\nSSH requires private keys to be readable only by the owner.\n\nClick 'Import & Reconnect' to copy the key into KeyTerm's storage with safe permissions (the original file is unchanged).")
        }
        .alert("Unable to Connect", isPresented: $appState.showConnectionValidationAlert) {
            Button("OK", role: .cancel) {
                appState.dismissConnectionValidationAlert()
            }
        } message: {
            Text(appState.connectionValidationMessage ?? "Please check the host settings.")
        }
    }

}


// MARK: - Password Input Sheet
struct PasswordInputSheet: View {
    let session: SSHSession
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var rememberPassword = false

    var body: some View {
        ZStack {
            // Subtle gradient background
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .windowBackgroundColor).opacity(0.95)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 24) {
                // Header with icon
                VStack(spacing: 12) {
                    Image(systemName: iconName)
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.cyan.opacity(0.8))
                        .symbolEffect(.pulse)
                    
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                    
                    Text(subtitle)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                
                VStack(spacing: 16) {
                    // Password field with custom styling
                    SecureField("", text: $password, prompt: Text("Enter password").foregroundStyle(.tertiary))
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, design: .monospaced))
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.cyan.opacity(0.3), lineWidth: 1)
                                )
                        )
                        .frame(width: 320)
                        .onSubmit {
                            submit()
                        }
                    
                    // Remember toggle with refined styling
                    Toggle(isOn: $rememberPassword) {
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                                .font(.caption)
                                .foregroundStyle(.cyan.opacity(0.7))
                            Text("Save to Keychain")
                                .font(.system(size: 13))
                        }
                    }
                    .toggleStyle(.checkbox)
                    .frame(width: 320, alignment: .leading)
                }
                
                // Action buttons
                HStack(spacing: 12) {
                    Button {
                        session.disconnect()
                        dismiss()
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 13, weight: .medium))
                            .frame(minWidth: 80)
                    }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    
                    Button {
                        submit()
                    } label: {
                        Text("Connect")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(minWidth: 80)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(password.isEmpty ? Color.gray.opacity(0.3) : Color.cyan)
                    )
                    .foregroundStyle(password.isEmpty ? Color.secondary : Color.white)
                }
                .padding(.top, 8)
            }
            .padding(32)
        }
        .frame(width: 450, height: 340)
    }

    private var iconName: String {
        switch session.state {
        case .waitingForPassphrase:
            return "lock.shield"
        default:
            return "lock.circle"
        }
    }

    private var title: String {
        switch session.state {
        case .waitingForPassphrase:
            return String(localized: "Private Key Passphrase")
        default:
            return String(localized: "Authentication Required")
        }
    }

    private var subtitle: String {
        switch session.state {
        case .waitingForPassphrase(let keyPath):
            return keyPath ?? String(localized: "Enter passphrase for private key")
        default:
            return session.host.connectionString
        }
    }

    private func submit() {
        session.rememberCredential = rememberPassword

        switch session.state {
        case .waitingForPassphrase(let keyPath):
            session.sendPassphrase(password, forKeyPath: keyPath)
        default:
            session.sendPassword(password)
        }
        dismiss()
    }
}

// MARK: - Sidebar View
struct SidebarView: View {
    @State private var appState = AppState.shared

    var body: some View {
        List(selection: $appState.selectedSidebarSection) {
            Section {
                SidebarItem(
                    icon: "server.rack",
                    title: "All Hosts",
                    iconColor: .green,
                    isSelected: appState.selectedSidebarSection == .allHosts
                )
                .tag(SidebarSection.allHosts)
            } header: {
                Text("Library")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }

            Section {
                SidebarItem(
                    icon: "key.fill",
                    title: "SSH Keys",
                    iconColor: .cyan,
                    isSelected: appState.selectedSidebarSection == .keys
                )
                .tag(SidebarSection.keys)

                SidebarItem(
                    icon: "apple.terminal",
                    title: "Snippets",
                    iconColor: .purple,
                    isSelected: appState.selectedSidebarSection == .snippets
                )
                .tag(SidebarSection.snippets)
            } header: {
                Text("Management")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }

            Section {
                SidebarItem(
                    icon: "waveform",
                    title: "Recordings",
                    iconColor: .orange,
                    isSelected: appState.selectedSidebarSection == .recordings
                )
                .tag(SidebarSection.recordings)

                SidebarItem(
                    icon: "arrow.left.arrow.right",
                    title: "SFTP",
                    iconColor: .teal,
                    isSelected: appState.selectedSidebarSection == .sftp
                )
                .tag(SidebarSection.sftp)
            } header: {
                Text("Tools")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("KeyTerm")
    }
}

// Helper view for sidebar items
struct SidebarItem: View {
    let icon: String
    let title: LocalizedStringKey
    let iconColor: Color
    let isSelected: Bool
    @State private var isHovering = false
    
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(iconColor.opacity(isSelected ? 1.0 : 0.7))
                .frame(width: 20)
            
            Text(title)
                .font(.system(size: 13))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Terminal Container View
struct TerminalContainerView: View {
    @State private var appState = AppState.shared
    var onAddHost: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Tab Bar
            if !appState.sessions.isEmpty {
                SessionTabBar(onAddHost: onAddHost)
            }

            // Terminal views: ZStack keeps all alive, only selected is visible
            if appState.sessions.isEmpty {
                EmptyStateView(onAddHost: onAddHost)
            } else {
                ZStack {
                    ForEach(appState.sessions) { session in
                        let isSelected = appState.currentSession?.id == session.id
                        TerminalSessionView(session: session, isFocused: isSelected)
                            .opacity(isSelected ? 1 : 0)
                            .allowsHitTesting(isSelected)
                    }
                }
            }
        }
    }
}

// MARK: - Terminal Session View
struct TerminalSessionView: View {
    let session: SSHSession
    var isFocused: Bool = true
    @State private var appState = AppState.shared

    /// Whether the terminal has ever been connected (once true, never goes back)
    @State private var hasConnected = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // Terminal: always in view tree so it receives all SSH output
                SwiftTermView(
                    session: session,
                    theme: appState.selectedTheme,
                    font: appState.terminalFont,
                    isFocused: isFocused && hasConnected
                )

                // Connection panel: covers terminal until first connection succeeds
                if !hasConnected {
                    ConnectionProgressPanel(session: session)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: hasConnected)
            .onChange(of: session.state) { _, newState in
                if case .connected = newState {
                    hasConnected = true
                }
            }
            .onAppear {
                if case .connected = session.state {
                    hasConnected = true
                }
            }

            // Status bar
            SessionStatusBar(session: session)
        }
    }
}

// MARK: - Connection Progress Panel (full replacement for terminal)
struct ConnectionProgressPanel: View {
    let session: SSHSession
    @State private var glowPulse = false
    @State private var ringRotation: Double = 0
    @State private var dotCount = 0
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            // Dark terminal-matching background
            Color(red: 0.06, green: 0.06, blue: 0.08)

            // Subtle radial glow that breathes
            RadialGradient(
                colors: [Color.cyan.opacity(glowPulse ? 0.07 : 0.02), Color.clear],
                center: .center,
                startRadius: 20,
                endRadius: 300
            )
            .animation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true), value: glowPulse)

            VStack(spacing: 0) {
                Spacer()

                // Host identity block
                VStack(spacing: 20) {
                    // Animated icon with spinning arc ring
                    ZStack {
                        // Outer rotating arc
                        Circle()
                            .trim(from: 0, to: 0.3)
                            .stroke(
                                Color.cyan.opacity(0.4),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                            )
                            .frame(width: 88, height: 88)
                            .rotationEffect(.degrees(ringRotation))

                        // Second arc, opposite direction
                        Circle()
                            .trim(from: 0, to: 0.2)
                            .stroke(
                                Color.cyan.opacity(0.2),
                                style: StrokeStyle(lineWidth: 1, lineCap: .round)
                            )
                            .frame(width: 96, height: 96)
                            .rotationEffect(.degrees(-ringRotation * 0.7))

                        // Static background circle
                        Circle()
                            .fill(Color.cyan.opacity(0.06))
                            .frame(width: 72, height: 72)

                        // Pulsing inner ring
                        Circle()
                            .stroke(Color.cyan.opacity(glowPulse ? 0.3 : 0.1), lineWidth: 1)
                            .frame(width: 72, height: 72)
                            .scaleEffect(glowPulse ? 1.05 : 1.0)

                        // Icon
                        HostIconView(iconName: session.host.iconName, size: 32)
                            .foregroundStyle(Color.cyan.opacity(0.9))
                    }

                    // Host info
                    VStack(spacing: 6) {
                        Text(session.host.displayName)
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)

                        Text(session.host.connectionString)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                }
                .padding(.bottom, 40)

                // Step list with entry animations
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(session.connectionLog.entries.enumerated()), id: \.element.id) { index, entry in
                        ConnectionStepRow(entry: entry, isLast: index == session.connectionLog.entries.count - 1)
                            .transition(.asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }
                .frame(width: 340)
                .animation(.easeOut(duration: 0.3), value: session.connectionLog.entries.count)

                Spacer()

                // Bottom hint with animated dots
                if session.connectionLog.isActive {
                    HStack(spacing: 6) {
                        Text("Establishing secure connection")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.2))

                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                Circle()
                                    .fill(Color.cyan.opacity(i < dotCount ? 0.5 : 0.1))
                                    .frame(width: 4, height: 4)
                                    .animation(.easeInOut(duration: 0.3), value: dotCount)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .onAppear {
            glowPulse = true
            withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) {
                ringRotation = 360
            }
        }
        .onReceive(timer) { _ in
            if session.connectionLog.isActive {
                dotCount = (dotCount % 3) + 1
            }
        }
    }
}

// MARK: - Connection Step Row
struct ConnectionStepRow: View {
    let entry: ConnectionLog.Entry
    let isLast: Bool

    @State private var dotPulse = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Timeline indicator
            VStack(spacing: 0) {
                // Status dot
                ZStack {
                    switch entry.status {
                    case .inProgress:
                        // Pulsing outer ring
                        Circle()
                            .fill(Color.cyan.opacity(dotPulse ? 0.3 : 0.1))
                            .frame(width: 18, height: 18)
                            .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: dotPulse)

                        Circle()
                            .fill(Color.cyan)
                            .frame(width: 8, height: 8)
                            .shadow(color: Color.cyan.opacity(0.6), radius: 4)

                    case .completed:
                        if entry.phase == .failed {
                            Circle()
                                .fill(Color.red.opacity(0.15))
                                .frame(width: 18, height: 18)
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.red)
                        } else {
                            Circle()
                                .fill(Color.green.opacity(0.15))
                                .frame(width: 18, height: 18)
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.green)
                        }

                    case .failed:
                        Circle()
                            .fill(Color.red.opacity(0.15))
                            .frame(width: 18, height: 18)
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.red)
                    }
                }
                .frame(width: 18, height: 18)

                // Connector line
                if !isLast {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 1, height: 20)
                }
            }

            // Content
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(textColor)

                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.2))
            }
            .padding(.top, -1)

            Spacer()
        }
        .onAppear {
            if entry.status == .inProgress {
                dotPulse = true
            }
        }
    }

    private var textColor: Color {
        switch entry.status {
        case .inProgress: return Color.cyan
        case .completed:
            return entry.phase == .failed ? .red : Color.white.opacity(0.5)
        case .failed: return .red
        }
    }

    private var lineColor: Color {
        switch entry.status {
        case .inProgress: return Color.cyan.opacity(0.2)
        case .completed:
            return entry.phase == .failed ? Color.red.opacity(0.2) : Color.green.opacity(0.2)
        case .failed: return Color.red.opacity(0.2)
        }
    }
}

// MARK: - Session Status Bar
struct SessionStatusBar: View {
    let session: SSHSession
    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: 12) {
            // Status indicator with glow effect and pulse animation
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.2))
                    .frame(width: 16, height: 16)
                    .blur(radius: 4)

                if session.isConnecting {
                    Circle()
                        .fill(statusColor.opacity(0.3))
                        .frame(width: 14, height: 14)
                        .scaleEffect(isPulsing ? 1.5 : 0.8)
                        .opacity(isPulsing ? 0 : 0.8)
                        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false), value: isPulsing)
                }

                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
            }
            .animation(.easeInOut(duration: 0.3), value: statusColor)
            .onChange(of: session.isConnecting) { _, isConnecting in
                isPulsing = isConnecting
            }
            .onAppear {
                isPulsing = session.isConnecting
            }

            Text(statusText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.secondary)
            
            Spacer()
            
            // Recording indicator (auto-recording when connected)
            if case .connected = session.state, session.isRecording {
                Button {
                    _ = session.stopRecording()
                    NotificationCenter.default.post(name: .recordingsDidChange, object: nil)
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .fill(Color.red.opacity(0.3))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect(1.3)
                                    .opacity(1)
                                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: session.isRecording)
                            )
                        Text("REC")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.red.opacity(0.15))
                    )
                }
                .buttonStyle(.plain)
                .help("Recording in progress (auto). Click to stop.")
            }

            // Session info
            if case .connected = session.state {
                Text("SSH")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.cyan.opacity(0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.cyan.opacity(0.1))
                    )
            }

            // Reconnect button (if disconnected/failed)
            if shouldShowReconnect {
                Button {
                    session.reconnect()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("Reconnect")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.cyan.opacity(0.15))
                )
                .foregroundStyle(.cyan)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.5))
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.clear, statusColor.opacity(0.05)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
        )
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .top
        )
    }

    private var statusColor: Color {
        switch session.state {
        case .connected:
            return Color(red: 0.2, green: 0.9, blue: 0.6) // Terminal green
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return Color(red: 1.0, green: 0.8, blue: 0.0) // Amber
        case .disconnected, .disconnecting:
            return Color.secondary.opacity(0.5)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3) // Soft red
        }
    }

    private var statusText: String {
        switch session.state {
        case .connected:
            return "● \(session.host.hostname)"
        case .connecting:
            return String(localized: "⟳ Establishing connection...")
        case .waitingForPassword:
            return String(localized: "🔐 Authentication required")
        case .waitingForPassphrase:
            return String(localized: "🔑 Passphrase required")
        case .waitingForHostKeyConfirm:
            return String(localized: "⚠️  Host key verification")
        case .disconnected:
            return String(localized: "○ Disconnected")
        case .disconnecting:
            return String(localized: "○ Closing connection...")
        case .failed(let error):
            return "✗ \(error.localizedDescription)"
        }
    }

    private var shouldShowReconnect: Bool {
        switch session.state {
        case .disconnected, .failed:
            return true
        default:
            return false
        }
    }
}

// MARK: - Session Tab Bar
struct SessionTabBar: View {
    @State private var appState = AppState.shared
    @State private var snippets: [Snippet] = []
    var onAddHost: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(appState.sessions.enumerated()), id: \.element.id) { index, session in
                        SessionTab(
                            session: session,
                            isSelected: appState.selectedSessionIndex == index,
                            onSelect: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    appState.selectedSessionIndex = index
                                }
                            },
                            onClose: {
                                appState.removeSession(at: index)
                            }
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Divider()
                .frame(height: 20)
                .padding(.vertical, 8)

            // Snippet Menu
            Menu {
                if snippets.isEmpty {
                    Text("No snippets")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snippets) { snippet in
                        Button {
                            sendSnippet(snippet)
                        } label: {
                            Label(snippet.title, systemImage: "terminal")
                        }
                    }

                    Divider()
                }

                Button {
                    appState.selectedSidebarSection = .snippets
                } label: {
                    Label("Manage Snippets...", systemImage: "gear")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "apple.terminal")
                        .font(.system(size: 11, weight: .medium))
                    Text("Snippets")
                        .font(.system(size: 11, weight: .medium))
                    if !snippets.isEmpty {
                        Text("\(snippets.count)")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(Color.purple.opacity(0.8))
                            )
                    }
                }
                .foregroundStyle(.purple)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.purple.opacity(0.08))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Send snippets to terminal")
            .onAppear {
                loadSnippets()
            }

            // SFTP button
            Button {
                if let session = appState.currentSession {
                    _ = appState.createSFTPSession(for: session.host)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .medium))
                    Text("SFTP")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.teal)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.teal.opacity(0.08))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Open SFTP for current host")
            .disabled(appState.currentSession == nil || !appState.currentSession!.isConnected)

            Divider()
                .frame(height: 20)
                .padding(.vertical, 8)

            // Add Tab Button
            Button {
                onAddHost()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
        }
        .onReceive(NotificationCenter.default.publisher(for: .snippetsDidChange)) { _ in
            loadSnippets()
        }
        .background(
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.8))
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.primary.opacity(0.02), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
        )
        .overlay(
            Rectangle()
                .frame(height: 0.5)
                .foregroundStyle(Color.primary.opacity(0.1)),
            alignment: .bottom
        )
    }

    private func loadSnippets() {
        snippets = (try? SnippetRepository.shared.getAll()) ?? []
    }

    private func sendSnippet(_ snippet: Snippet) {
        guard let session = appState.currentSession else { return }

        // Mark as used
        try? SnippetRepository.shared.updateLastUsed(snippet)

        // Render and send
        let command = snippet.render(with: session.host)
        session.write(command)
    }
}

struct SessionTab: View {
    let session: SSHSession
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            // Status indicator with glow
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.3))
                    .frame(width: 12, height: 12)
                    .blur(radius: 2)
                
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
            }

            Text(session.title)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)

            // Close button
            if isHovering || isSelected {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(tabBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isSelected ? statusColor.opacity(0.3) : Color.clear,
                            lineWidth: 1
                        )
                )
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .onTapGesture(perform: onSelect)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
    }

    private var statusColor: Color {
        switch session.state {
        case .connected:
            return Color(red: 0.2, green: 0.9, blue: 0.6)
        case .connecting, .waitingForPassword, .waitingForPassphrase, .waitingForHostKeyConfirm:
            return Color(red: 1.0, green: 0.8, blue: 0.0)
        case .disconnected, .disconnecting:
            return Color.secondary.opacity(0.5)
        case .failed:
            return Color(red: 1.0, green: 0.3, blue: 0.3)
        }
    }
    
    private var tabBackground: Color {
        if isSelected {
            return Color(nsColor: .controlBackgroundColor).opacity(0.8)
        } else if isHovering {
            return Color(nsColor: .controlBackgroundColor).opacity(0.4)
        } else {
            return Color.clear
        }
    }
}

// MARK: - Empty State
struct EmptyStateView: View {
    @State private var appState = AppState.shared
    var onAddHost: () -> Void
    @State private var animateIcon = false

    var body: some View {
        ZStack {
            // Subtle grid pattern background
            GeometryReader { geometry in
                Path { path in
                    let spacing: CGFloat = 40
                    // Vertical lines
                    for x in stride(from: 0, through: geometry.size.width, by: spacing) {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                    // Horizontal lines
                    for y in stride(from: 0, through: geometry.size.height, by: spacing) {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.03), lineWidth: 0.5)
            }
            
            VStack(spacing: 24) {
                // Terminal icon with animated border
                ZStack {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.5), Color.cyan.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(animateIcon ? 360 : 0))
                        .animation(.linear(duration: 20).repeatForever(autoreverses: false), value: animateIcon)
                    
                    Image(systemName: "terminal.fill")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.cyan.opacity(0.8), Color.cyan.opacity(0.5)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .symbolEffect(.breathe)
                }
                .padding(.bottom, 8)

                VStack(spacing: 8) {
                    Text("No Active Sessions")
                        .font(.system(size: 24, weight: .semibold))
                    
                    Text("Connect to a server to get started")
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // Action buttons
                VStack(spacing: 12) {
                    Button {
                        onAddHost()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 14))
                            Text("Add New Host")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.cyan, Color.cyan.opacity(0.8)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: Color.cyan.opacity(0.3), radius: 8, y: 4)
                        )
                    }
                    .buttonStyle(.plain)
                    
                    // Keyboard shortcut hint
                    HStack(spacing: 4) {
                        Text("⌘N")
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                        Text("to add a new host")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(.tertiary)
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.3))
        .onAppear {
            animateIcon = true
        }
    }
}

#Preview {
    ContentView()
}
