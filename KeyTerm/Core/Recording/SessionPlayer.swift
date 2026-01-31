//
//  SessionPlayer.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Asciicast v2 event
struct AsciicastEvent {
    let elapsed: TimeInterval
    let type: String  // "o" output, "i" input, "r" resize
    let data: String
}

/// Asciicast v2 header
struct AsciicastHeader {
    let version: Int
    let width: Int
    let height: Int
    let timestamp: Int
    let title: String
}

/// Plays back asciicast v2 recordings with seek, speed control, and pause
@Observable
@MainActor
final class SessionPlayer {

    // MARK: - State

    enum PlaybackState: Equatable {
        case idle
        case playing
        case paused
        case finished
    }

    private(set) var state: PlaybackState = .idle
    private(set) var currentTime: TimeInterval = 0
    private(set) var totalDuration: TimeInterval = 0
    private(set) var header: AsciicastHeader?

    var playbackSpeed: Double = 1.0
    var onOutput: ((String) -> Void)?
    var onResize: ((Int, Int) -> Void)?
    /// Called to clear the terminal (e.g. before seek replay)
    var onResetTerminal: (() -> Void)?

    // MARK: - Private

    private var events: [AsciicastEvent] = []
    private var currentEventIndex = 0
    private var playbackTimer: Timer?
    private var lastTickTime: Date?

    // MARK: - Load

    func load(filePath: String) {
        guard let data = FileManager.default.contents(atPath: filePath),
              let content = String(data: data, encoding: .utf8) else {
            return
        }

        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }

        // Parse header (first line)
        if let headerData = lines[0].data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any] {
            header = AsciicastHeader(
                version: json["version"] as? Int ?? 2,
                width: json["width"] as? Int ?? 80,
                height: json["height"] as? Int ?? 24,
                timestamp: json["timestamp"] as? Int ?? 0,
                title: json["title"] as? String ?? ""
            )
        }

        // Parse events (remaining lines)
        events = []
        for i in 1..<lines.count {
            if let event = parseEvent(lines[i]) {
                events.append(event)
            }
        }

        // Calculate duration
        totalDuration = events.last?.elapsed ?? 0
        state = .idle
        currentTime = 0
        currentEventIndex = 0
    }

    // MARK: - Playback Control

    func play() {
        guard !events.isEmpty else { return }

        if state == .finished {
            currentTime = 0
            currentEventIndex = 0
        }

        state = .playing
        lastTickTime = Date()
        startTimer()
    }

    func pause() {
        guard state == .playing else { return }
        state = .paused
        stopTimer()
    }

    func togglePlayPause() {
        switch state {
        case .playing:
            pause()
        case .paused, .idle, .finished:
            play()
        }
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = state == .playing
        stopTimer()

        currentTime = max(0, min(time, totalDuration))

        // Clear terminal before replaying events from scratch
        onResetTerminal?()

        // Reset and replay all events up to the seek point
        currentEventIndex = 0

        // Find the event index at the target time
        while currentEventIndex < events.count && events[currentEventIndex].elapsed <= currentTime {
            let event = events[currentEventIndex]
            emitEvent(event)
            currentEventIndex += 1
        }

        if wasPlaying {
            state = .playing
            lastTickTime = Date()
            startTimer()
        } else {
            state = currentEventIndex >= events.count ? .finished : .paused
        }
    }

    /// Instantly display all output events (no time delay)
    func displayAll() {
        guard !events.isEmpty else { return }
        stopTimer()

        onResetTerminal?()

        for event in events {
            emitEvent(event)
        }

        currentTime = totalDuration
        currentEventIndex = events.count
        state = .finished
    }

    func stop() {
        stopTimer()
        state = .idle
        currentTime = 0
        currentEventIndex = 0
    }

    // MARK: - Private

    private func parseEvent(_ line: String) -> AsciicastEvent? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              json.count >= 3,
              let elapsed = json[0] as? Double,
              let type = json[1] as? String,
              let eventData = json[2] as? String else {
            return nil
        }
        return AsciicastEvent(elapsed: elapsed, type: type, data: eventData)
    }

    private func startTimer() {
        // 60fps tick for smooth playback
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func stopTimer() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        lastTickTime = nil
    }

    private func tick() {
        guard state == .playing, let lastTick = lastTickTime else { return }

        let now = Date()
        let delta = now.timeIntervalSince(lastTick) * playbackSpeed
        lastTickTime = now
        currentTime += delta

        // Emit events that have elapsed
        while currentEventIndex < events.count && events[currentEventIndex].elapsed <= currentTime {
            let event = events[currentEventIndex]
            emitEvent(event)
            currentEventIndex += 1
        }

        // Check if finished
        if currentEventIndex >= events.count {
            state = .finished
            stopTimer()
        }
    }

    private func emitEvent(_ event: AsciicastEvent) {
        switch event.type {
        case "o":
            onOutput?(event.data)
        case "r":
            let parts = event.data.split(separator: "x")
            if parts.count == 2, let cols = Int(parts[0]), let rows = Int(parts[1]) {
                onResize?(cols, rows)
            }
        default:
            break
        }
    }
}
