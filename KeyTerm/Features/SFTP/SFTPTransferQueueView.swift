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

                Text("\(transfers.count)")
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

            if transfers.isEmpty {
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
                        ForEach(transfers) { transfer in
                            transferRow(transfer)

                            if transfer.id != transfers.last?.id {
                                Divider().padding(.leading, 40)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 200)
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
            }

            Spacer()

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
        case .queued: return "Queued"
        case .inProgress: return "Active"
        case .completed: return "Done"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }
}
