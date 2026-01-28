//
//  HostIconPicker.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/28.
//

import SwiftUI

/// An icon entry that can be either an asset image or an SF Symbol
struct HostIconEntry: Identifiable {
    let id: String        // stored in Host.iconName
    let label: String
    let isAsset: Bool     // true = asset image, false = SF Symbol

    /// Asset image icons (Linux distro logos from server-logos)
    static let distroIcons: [HostIconEntry] = [
        .init(id: "asset:server-ubuntu",    label: "Ubuntu",    isAsset: true),
        .init(id: "asset:server-debian",    label: "Debian",    isAsset: true),
        .init(id: "asset:server-centos",    label: "CentOS",    isAsset: true),
        .init(id: "asset:server-fedora",    label: "Fedora",    isAsset: true),
        .init(id: "asset:server-redhat",    label: "Red Hat",   isAsset: true),
        .init(id: "asset:server-alpine",    label: "Alpine",    isAsset: true),
        .init(id: "asset:server-opensuse",  label: "openSUSE",  isAsset: true),
    ]

    /// SF Symbol icons (roles & general)
    static let symbolIcons: [HostIconEntry] = [
        .init(id: "sf:server.rack",        label: "Server",    isAsset: false),
        .init(id: "sf:desktopcomputer",    label: "Linux",     isAsset: false),
        .init(id: "sf:macbook",            label: "macOS",     isAsset: false),
        .init(id: "sf:pc",                 label: "Windows",   isAsset: false),
        .init(id: "sf:globe",              label: "Web",       isAsset: false),
        .init(id: "sf:cylinder",           label: "Database",  isAsset: false),
        .init(id: "sf:cloud",              label: "Cloud",     isAsset: false),
        .init(id: "sf:shippingbox",        label: "Container", isAsset: false),
        .init(id: "sf:network",            label: "Router",    isAsset: false),
        .init(id: "sf:externaldrive",      label: "Storage",   isAsset: false),
        .init(id: "sf:waveform.path.ecg",  label: "Monitor",   isAsset: false),
        .init(id: "sf:chevron.left.forwardslash.chevron.right", label: "Dev", isAsset: false),
    ]

    /// Extract the actual resource name from the id
    var resourceName: String {
        if isAsset {
            return String(id.dropFirst("asset:".count))
        } else {
            return String(id.dropFirst("sf:".count))
        }
    }
}

/// Resolve a Host.iconName to a SwiftUI view
struct HostIconView: View {
    let iconName: String?
    var size: CGFloat = 18

    var body: some View {
        if let name = iconName {
            if name.hasPrefix("asset:") {
                let assetName = String(name.dropFirst("asset:".count))
                Image(assetName)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else if name.hasPrefix("sf:") {
                let sfName = String(name.dropFirst("sf:".count))
                Image(systemName: sfName)
                    .font(.system(size: size * 0.75, weight: .medium))
                    .frame(width: size, height: size)
            } else {
                // Legacy: plain SF Symbol name (from before this refactor)
                Image(systemName: name)
                    .font(.system(size: size * 0.75, weight: .medium))
                    .frame(width: size, height: size)
            }
        } else {
            Image(systemName: "server.rack")
                .font(.system(size: size * 0.75, weight: .medium))
                .frame(width: size, height: size)
        }
    }
}

/// Grid view for selecting a host icon
struct HostIconPicker: View {
    @Binding var selectedIcon: String?
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem](repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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

            // Distro logos section
            VStack(alignment: .leading, spacing: 10) {
                Text("LINUX DISTROS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HostIconEntry.distroIcons) { icon in
                        iconButton(for: icon)
                    }
                }
            }

            Divider()
                .padding(.vertical, 2)

            // SF Symbol section
            VStack(alignment: .leading, spacing: 10) {
                Text("GENERAL")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(HostIconEntry.symbolIcons) { icon in
                        iconButton(for: icon)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    @ViewBuilder
    private func iconButton(for icon: HostIconEntry) -> some View {
        let isSelected = selectedIcon == icon.id
        Button {
            selectedIcon = icon.id
            dismiss()
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isSelected ? Color.cyan.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? Color.cyan : Color.clear, lineWidth: 1.5)
                        )
                        .frame(width: 46, height: 46)

                    if icon.isAsset {
                        Image(icon.resourceName)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 26, height: 26)
                    } else {
                        Image(systemName: icon.resourceName)
                            .font(.system(size: 18))
                            .foregroundStyle(isSelected ? .cyan : .primary)
                    }
                }

                Text(icon.label)
                    .font(.system(size: 9))
                    .foregroundStyle(isSelected ? .cyan : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}
