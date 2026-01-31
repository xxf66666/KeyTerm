//
//  SessionRecorder.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Records terminal session data in asciicast v2 format (JSON Lines)
/// Thread-safe: all writes happen on a dedicated serial queue with buffered I/O
final class SessionRecorder: @unchecked Sendable {

    // MARK: - Properties

    private let recordingId: UUID
    let filePath: String
    private let queue = DispatchQueue(label: "com.keyterm.recorder", qos: .utility)
    private var fileHandle: FileHandle?
    private var startTime: Date?
    private var buffer = Data()
    private var flushTimer: DispatchSourceTimer?
    private var headerWritten = false

    /// Terminal dimensions at recording start
    private var cols: Int
    private var rows: Int

    /// Host info for header
    private let hostTitle: String

    /// Whether recording is active
    private(set) var isRecording = false

    private static let bufferThreshold = 4096 // 4KB
    private static let flushInterval: TimeInterval = 0.2

    // MARK: - Init

    init(recordingId: UUID, filePath: String, cols: Int, rows: Int, hostTitle: String) {
        self.recordingId = recordingId
        self.filePath = filePath
        self.cols = cols
        self.rows = rows
        self.hostTitle = hostTitle
    }

    // MARK: - Start / Stop

    func start() {
        queue.async { [self] in
            guard !isRecording else { return }

            // Create file
            FileManager.default.createFile(atPath: filePath, contents: nil)
            guard let handle = FileHandle(forWritingAtPath: filePath) else {
                print("[SessionRecorder] Failed to open file for writing: \(filePath)")
                return
            }
            fileHandle = handle
            startTime = Date()
            isRecording = true
            headerWritten = false

            // Write header
            writeHeader()

            // Start flush timer
            startFlushTimer()
        }
    }

    func stop() -> (duration: TimeInterval, fileSize: Int64) {
        var result: (duration: TimeInterval, fileSize: Int64) = (0, 0)

        queue.sync { [self] in
            guard isRecording else { return }

            isRecording = false
            flushTimer?.cancel()
            flushTimer = nil

            // Flush remaining buffer
            flushBuffer()

            // Get final stats
            if let start = startTime {
                result.duration = Date().timeIntervalSince(start)
            }
            if let handle = fileHandle {
                result.fileSize = Int64(handle.offsetInFile)
                handle.closeFile()
            }
            fileHandle = nil
        }

        return result
    }

    // MARK: - Record Events

    /// Record terminal output data
    func recordOutput(_ data: Data) {
        guard isRecording, let text = String(data: data, encoding: .utf8) else { return }
        writeEvent(elapsed: elapsed, type: "o", data: text)
    }

    /// Record user input data
    func recordInput(_ data: Data) {
        guard isRecording, let text = String(data: data, encoding: .utf8) else { return }
        writeEvent(elapsed: elapsed, type: "i", data: text)
    }

    /// Record terminal resize
    func recordResize(cols: Int, rows: Int) {
        guard isRecording else { return }
        self.cols = cols
        self.rows = rows
        writeEvent(elapsed: elapsed, type: "r", data: "\(cols)x\(rows)")
    }

    // MARK: - Private

    private var elapsed: TimeInterval {
        guard let start = startTime else { return 0 }
        return Date().timeIntervalSince(start)
    }

    private func writeHeader() {
        let timestamp = Int(startTime?.timeIntervalSince1970 ?? Date().timeIntervalSince1970)
        let header: [String: Any] = [
            "version": 2,
            "width": cols,
            "height": rows,
            "timestamp": timestamp,
            "title": hostTitle
        ]

        if let jsonData = try? JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]) {
            var line = jsonData
            line.append(contentsOf: [0x0A]) // newline
            buffer.append(line)
            headerWritten = true
        }
    }

    private func writeEvent(elapsed: TimeInterval, type: String, data: String) {
        queue.async { [self] in
            guard isRecording, headerWritten else { return }

            // Escape JSON string manually for performance
            let escaped = escapeJSON(data)
            let line = "[\(String(format: "%.6f", elapsed)), \"\(type)\", \"\(escaped)\"]\n"
            if let lineData = line.data(using: .utf8) {
                buffer.append(lineData)

                if buffer.count >= Self.bufferThreshold {
                    flushBuffer()
                }
            }
        }
    }

    private func flushBuffer() {
        // Must be called on queue
        guard !buffer.isEmpty, let handle = fileHandle else { return }
        handle.write(buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    private func startFlushTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + Self.flushInterval,
            repeating: Self.flushInterval
        )
        timer.setEventHandler { [weak self] in
            self?.flushBuffer()
        }
        timer.resume()
        flushTimer = timer
    }

    private func escapeJSON(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        for char in string {
            switch char {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                let scalar = char.unicodeScalars.first!
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.append(char)
                }
            }
        }
        return result
    }
}
