//
//  RecordingPlayerView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import SwiftUI

// MARK: - Log Entry

struct RecordingLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let type: EntryType
    let content: String

    enum EntryType {
        case input
        case output
        case resize

        var label: String {
            switch self {
            case .input: "INPUT"
            case .output: "OUTPUT"
            case .resize: "RESIZE"
            }
        }

        var color: Color {
            switch self {
            case .input: .green
            case .output: .primary
            case .resize: .secondary
            }
        }
    }
}

// MARK: - Recording Log View

struct RecordingLogView: View {
    let filePath: String

    @State private var entries: [RecordingLogEntry] = []
    @State private var isLoading = true

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                emptyState
            } else {
                logContent
            }
        }
        .background(Color(red: 0.08, green: 0.08, blue: 0.1))
        .task { parseFile() }
    }

    // MARK: - Views

    private var logContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(entries) { entry in
                    logRow(entry)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("无日志记录")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func logRow(_ entry: RecordingLogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // Timestamp
            Text(Self.timestampFormatter.string(from: entry.timestamp))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 148, alignment: .trailing)

            // Type badge
            Text(entry.type.label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(entry.type.color.opacity(0.7))
                .frame(width: 56)

            // Content
            Text(entry.content)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(
                    entry.type == .input
                        ? Color.green.opacity(0.9)
                        : Color.primary.opacity(0.85)
                )
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(entry.type == .input ? Color.green.opacity(0.04) : Color.clear)
    }

    // MARK: - Parsing

    private func parseFile() {
        defer { isLoading = false }

        guard let data = FileManager.default.contents(atPath: filePath),
              let content = String(data: data, encoding: .utf8) else { return }

        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard lines.count > 1 else { return }

        // Parse header (line 0) to get recording start timestamp
        var baseTimestamp: TimeInterval = 0
        if let headerData = lines[0].data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
           let ts = json["timestamp"] as? Int {
            baseTimestamp = TimeInterval(ts)
        }

        // Parse events (skip header)
        var rawEvents: [(TimeInterval, String, String)] = []
        for i in 1..<lines.count {
            guard let lineData = lines[i].data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: lineData) as? [Any],
                  json.count >= 3,
                  let elapsed = json[0] as? Double,
                  let type = json[1] as? String,
                  let text = json[2] as? String else { continue }
            rawEvents.append((elapsed, type, text))
        }

        entries = Self.buildLogEntries(rawEvents, baseTimestamp: baseTimestamp)
    }

    // MARK: - State-machine log builder

    /// Build log entries from the **output stream**, using input events only
    /// to detect Enter (command boundaries).
    ///
    /// Strategy:
    /// - ALL output events are accumulated (including echo, tab completion, etc.)
    /// - Input events are only used to detect Enter keypresses
    /// - When a new command starts (first keystroke after previous command's output),
    ///   the accumulated output is flushed as one block
    /// - Each block is split at the first newline:
    ///   first line = executed command (INPUT), rest = command result (OUTPUT)
    /// - This captures tab completion, arrow-key history recall, etc. correctly
    ///   because the terminal echo contains the actual executed command
    private static func buildLogEntries(
        _ rawEvents: [(TimeInterval, String, String)],
        baseTimestamp: TimeInterval
    ) -> [RecordingLogEntry] {
        enum Phase { case initial, typing, afterEnter }

        var phase: Phase = .initial
        var outputBuffer = ""
        var blockStartElapsed: TimeInterval = 0
        var enterElapsed: TimeInterval = 0
        var entries: [RecordingLogEntry] = []

        /// Flush the accumulated output as a log block.
        /// - initial block → single OUTPUT entry (welcome message, first prompt)
        /// - command block → split at first \n: INPUT (command) + OUTPUT (result)
        func flushBlock(isInitial: Bool) {
            let text = stripANSI(outputBuffer).trimmingCharacters(in: .whitespacesAndNewlines)
            outputBuffer = ""
            guard !text.isEmpty else { return }

            if isInitial {
                entries.append(RecordingLogEntry(
                    timestamp: Date(timeIntervalSince1970: baseTimestamp + blockStartElapsed),
                    type: .output,
                    content: text
                ))
                return
            }

            // Command block: first line is the executed command, rest is output
            let ts = Date(timeIntervalSince1970: baseTimestamp + enterElapsed)

            if let idx = text.firstIndex(of: "\n") {
                let command = String(text[..<idx]).trimmingCharacters(in: .whitespaces)
                let output = String(text[text.index(after: idx)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                if !command.isEmpty {
                    entries.append(RecordingLogEntry(
                        timestamp: ts, type: .input, content: command
                    ))
                }
                if !output.isEmpty {
                    entries.append(RecordingLogEntry(
                        timestamp: ts, type: .output, content: output
                    ))
                }
            } else {
                // No newline → no visible command output (e.g. empty Enter)
                entries.append(RecordingLogEntry(
                    timestamp: ts, type: .output, content: text
                ))
            }
        }

        for (elapsed, type, data) in rawEvents {
            switch type {

            // ── Output: always accumulate ─────────────────────
            case "o":
                if outputBuffer.isEmpty { blockStartElapsed = elapsed }
                outputBuffer += data

            // ── Input: detect Enter for command boundaries ────
            case "i":
                // Transitioning into a new command? Flush previous block.
                if phase == .initial {
                    flushBlock(isInitial: true)
                    phase = .typing
                } else if phase == .afterEnter {
                    flushBlock(isInitial: false)
                    phase = .typing
                }

                // Check if this input contains Enter
                if data.contains(where: { $0 == "\r" || $0 == "\n" }) {
                    enterElapsed = elapsed
                    phase = .afterEnter
                }

            // ── Resize ────────────────────────────────────────
            case "r":
                entries.append(RecordingLogEntry(
                    timestamp: Date(timeIntervalSince1970: baseTimestamp + elapsed),
                    type: .resize,
                    content: data.replacingOccurrences(of: "x", with: " × ")
                ))

            default:
                break
            }
        }

        // Flush remaining buffer
        flushBlock(isInitial: phase == .initial)

        return entries
    }

    // MARK: - Text Helpers

    /// Strip ANSI escape sequences and normalize control characters
    private static func stripANSI(_ text: String) -> String {
        var s = text
        // CSI: ESC [ params letter
        s = s.replacingOccurrences(of: "\\x{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        // OSC: ESC ] ... BEL
        s = s.replacingOccurrences(of: "\\x{1B}\\][^\\x{07}]*\\x{07}", with: "", options: .regularExpression)
        // Charset: ESC ( or ESC )
        s = s.replacingOccurrences(of: "\\x{1B}[()].", with: "", options: .regularExpression)
        // Other ESC + single char
        s = s.replacingOccurrences(of: "\\x{1B}.", with: "", options: .regularExpression)
        // Remove BEL characters (tab completion bell)
        s = s.replacingOccurrences(of: "\u{07}", with: "")
        // Normalize line endings: \r\n → \n, standalone \r → \n
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        s = s.replacingOccurrences(of: "\r", with: "\n")
        // Collapse consecutive newlines
        s = s.replacingOccurrences(of: "\\n{2,}", with: "\n", options: .regularExpression)
        return s
    }
}
