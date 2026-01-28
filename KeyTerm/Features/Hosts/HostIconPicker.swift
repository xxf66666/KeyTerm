//
//  HostIconPicker.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI

/// Preset icons for host identification
enum HostIcon: CaseIterable {
    // OS types
    case linux, ubuntu, debian, centos, macos, windows

    // Server roles
    case web, database, cloud, container

    // General
    case server, router, storage, monitor, code

    var sfSymbol: String {
        switch self {
        case .linux: return "desktopcomputer"
        case .ubuntu: return "desktopcomputer"
        case .debian: return "desktopcomputer"
        case .centos: return "desktopcomputer"
        case .macos: return "macbook"
        case .windows: return "pc"
        case .web: return "globe"
        case .database: return "cylinder"
        case .cloud: return "cloud"
        case .container: return "shippingbox"
        case .server: return "server.rack"
        case .router: return "network"
        case .storage: return "externaldrive"
        case .monitor: return "waveform.path.ecg"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var label: String {
        switch self {
        case .linux: return "Linux"
        case .ubuntu: return "Ubuntu"
        case .debian: return "Debian"
        case .centos: return "CentOS"
        case .macos: return "macOS"
        case .windows: return "Windows"
        case .web: return "Web"
        case .database: return "Database"
        case .cloud: return "Cloud"
        case .container: return "Container"
        case .server: return "Server"
        case .router: return "Router"
        case .storage: return "Storage"
        case .monitor: return "Monitor"
        case .code: return "Dev"
        }
    }

    static var allSymbols: [String] {
        allCases.map(\.sfSymbol)
    }
}

/// Grid view for selecting a host icon
struct HostIconPicker: View {
    @Binding var selectedIcon: String?
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem](repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Text("Choose Icon")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                if selectedIcon != nil {
                    Button("Clear") {
                        selectedIcon = nil
                        dismiss()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(HostIcon.allCases, id: \.sfSymbol) { icon in
                    let isSelected = selectedIcon == icon.sfSymbol
                    Button {
                        selectedIcon = icon.sfSymbol
                        dismiss()
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isSelected ? Color.cyan.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(isSelected ? Color.cyan : Color.clear, lineWidth: 1.5)
                                    )
                                    .frame(width: 48, height: 48)

                                Image(systemName: icon.sfSymbol)
                                    .font(.system(size: 20))
                                    .foregroundStyle(isSelected ? .cyan : .primary)
                            }

                            Text(icon.label)
                                .font(.system(size: 10))
                                .foregroundStyle(isSelected ? .cyan : .secondary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}
