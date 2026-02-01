//
//  SFTPTransferQueueView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

/// Bottom panel showing active and recent transfers
struct SFTPTransferQueueView: View {
    let transfers: [SFTPTransfer]
    var onRetry: ((SFTPTransfer) -> Void)?

    @State private var hiddenIds: Set<UUID> = []

    private var visibleTransfers: [SFTPTransfer] {
        transfers.filter { !hiddenIds.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.arrow.down.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.teal)
                Text("Transfers")
                    .font(.system(size: 12, weight: .semibold))

                Spacer()

                Text("\(visibleTransfers.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(Color.teal.opacity(0.7))
                    )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            if visibleTransfers.isEmpty {
                HStack {
                    Spacer()
                    Text("No active transfers")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleTransfers) { transfer in
                            transferRow(transfer)
                                .transition(.opacity.combined(with: .move(edge: .trailing)))

                            if transfer.id != visibleTransfers.last?.id {
                                Divider().padding(.leading, 40)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 200)
        .onChange(of: transfers) { _, newTransfers in
            scheduleAutoRemove(newTransfers)
        }
    }

    private func transferRow(_ transfer: SFTPTransfer) -> some View {
        HStack(spacing: 10) {
            // Direction icon
            Image(systemName: transfer.directionIcon)
                .font(.system(size: 14))
                .foregroundStyle(transfer.direction == .upload ? Color.blue : Color.green)

            VStack(alignment: .leading, spacing: 3) {
                Text(transfer.fileName)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)

                // Progress bar for active transfers
                if transfer.status == .inProgress {
                    ProgressView(value: transfer.progress)
                        .tint(.teal)
                        .frame(maxWidth: .infinity)
                }

                // Error message for failed transfers
                if transfer.status == .failed, let error = transfer.errorMessage {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.red.opacity(0.8))
                        .lineLimit(1)
                }
            }

            Spacer()

            // Retry button for failed transfers
            if transfer.status == .failed {
                Button {
                    onRetry?(transfer)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                        Text("Retry")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.orange.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
            }

            // Status
            statusBadge(transfer.status)

            // Size
            Text(transfer.formattedFileSize)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func statusBadge(_ status: SFTPTransferStatus) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(statusColor(status))
                .frame(width: 6, height: 6)

            Text(statusText(status))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(statusColor(status))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(statusColor(status).opacity(0.1))
        )
    }

    private func statusColor(_ status: SFTPTransferStatus) -> Color {
        switch status {
        case .queued: return .secondary
        case .inProgress: return .teal
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }

    private func statusText(_ status: SFTPTransferStatus) -> String {
        switch status {
        case .queued: return String(localized: "Queued")
        case .inProgress: return String(localized: "Active")
        case .completed: return String(localized: "Done")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        }
    }

    private func scheduleAutoRemove(_ transfers: [SFTPTransfer]) {
        for transfer in transfers where transfer.status == .completed {
            guard !hiddenIds.contains(transfer.id) else { continue }
            let transferId = transfer.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                withAnimation(.easeOut(duration: 0.3)) {
                    _ = hiddenIds.insert(transferId)
                }
            }
        }
    }
}
