//
//  SessionPlayer.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// 终端会话回放器模块
// ============================================================================
// 本文件实现了 asciicast v2 格式录制文件的回放功能，支持播放、暂停、
// 跳转（seek）、倍速播放和全量显示等操作。
//
// 回放算法概述：
//   - 使用 60fps 的 Timer 驱动回放，每次 tick 计算实际经过的时间
//   - 根据播放速度系数（playbackSpeed）调整时间推进速率
//   - 遍历事件数组，将所有 elapsed <= currentTime 的事件发射出去
//   - seek 操作通过"重置终端 + 从头重放到目标时间点"实现
//
// 时间模型：
//   - currentTime: 当前回放进度（虚拟时间），受 playbackSpeed 影响
//   - lastTickTime: 上一次 tick 的真实时间（Date），用于计算 delta
//   - delta = (now - lastTickTime) * playbackSpeed
//   - 每次 tick 将 delta 累加到 currentTime
//
// 事件调度：
//   - 事件按 elapsed 时间戳升序排列
//   - currentEventIndex 追踪下一个待发射的事件索引
//   - tick 中以 while 循环连续发射所有 elapsed <= currentTime 的事件
//   - 这确保即使 tick 间隔跳过了多个事件，也不会遗漏
//
// seek 实现策略：
//   - 由于终端状态是有状态的（每个字符输出都会改变终端），
//     无法直接跳到某个时间点。
//   - 因此 seek 的实现是：清空终端 -> 从头重放所有事件到目标时间点
//   - 这保证了终端状态的正确性，但对于很长的录制可能有性能开销
//
// 线程模型：
//   - 标记为 @MainActor，所有状态变更和回调在主线程执行
//   - Timer 回调通过 Task { @MainActor } 调度到主线程
// ============================================================================

import Foundation

// MARK: - Asciicast v2 数据结构

/// asciicast v2 事件
///
/// 表示录制文件中的一个事件条目，对应 JSON 数组 `[elapsed, type, data]`。
struct AsciicastEvent {
    /// 距录制开始的秒数（相对时间戳）
    let elapsed: TimeInterval
    /// 事件类型："o" = 终端输出, "i" = 用户输入, "r" = 终端尺寸变更
    let type: String
    /// 事件数据内容（输出/输入的文本，或 "列数x行数" 格式的尺寸）
    let data: String
}

// MARK: - 文件行读取器

private final class FileLineReader {
    private let handle: FileHandle
    private let chunkSize: Int
    private var buffer = Data()
    private var bufferOffset: UInt64 = 0
    private var reachedEOF = false

    init?(url: URL, chunkSize: Int = 64 * 1024) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        self.handle = handle
        self.chunkSize = chunkSize
    }

    func close() {
        try? handle.close()
    }

    func nextLine() -> (line: String, offset: UInt64, length: Int)? {
        let newline = Data([0x0A])
        while true {
            if let range = buffer.firstRange(of: newline) {
                let lineData = buffer.subdata(in: 0..<range.lowerBound)
                let lineOffset = bufferOffset
                let length = range.upperBound
                buffer.removeSubrange(0..<range.upperBound)
                bufferOffset += UInt64(length)
                let line = String(data: lineData, encoding: .utf8) ?? ""
                return (line: line, offset: lineOffset, length: length)
            }

            if reachedEOF {
                guard !buffer.isEmpty else { return nil }
                let lineData = buffer
                let lineOffset = bufferOffset
                let length = buffer.count
                buffer.removeAll()
                bufferOffset += UInt64(length)
                let line = String(data: lineData, encoding: .utf8) ?? ""
                return (line: line, offset: lineOffset, length: length)
            }

            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty {
                reachedEOF = true
            } else {
                buffer.append(chunk)
            }
        }
    }
}

/// asciicast v2 事件索引
///
/// 仅保存事件元数据与文件偏移，避免将整段录制内容常驻内存。
struct AsciicastEventIndex {
    /// 距录制开始的秒数（相对时间戳）
    let elapsed: TimeInterval
    /// 事件类型："o" / "i" / "r"
    let type: String
    /// 事件在文件中的字节偏移
    let offset: UInt64
    /// 事件所在行的字节长度（含换行符）
    let length: Int
}

/// asciicast v2 文件头
///
/// 表示录制文件的第一行（JSON 对象），包含录制的元信息。
struct AsciicastHeader {
    /// 格式版本号（固定为 2）
    let version: Int
    /// 录制时终端的列数（宽度）
    let width: Int
    /// 录制时终端的行数（高度）
    let height: Int
    /// 录制开始的 Unix 时间戳
    let timestamp: Int
    /// 录制标题（通常为主机名）
    let title: String
}

// MARK: - 终端会话回放器

/// 终端会话回放器，支持 asciicast v2 格式录制文件的回放
///
/// 提供完整的回放控制功能：播放、暂停、跳转、倍速、全量显示。
/// 通过回调（onOutput/onResize/onResetTerminal）将事件传递给终端视图。
///
/// ## 使用流程
/// 1. 创建实例
/// 2. 调用 `load(filePath:)` 加载录制文件
/// 3. 设置回调（onOutput、onResize、onResetTerminal）
/// 4. 调用 `play()` 开始回放
/// 5. 通过 `pause()`/`seek(to:)`/`playbackSpeed` 控制回放
///
/// ## 回放算法
/// 使用 60fps Timer 驱动，每帧计算时间增量并发射到期事件：
/// ```
/// tick() {
///     delta = (now - lastTickTime) * playbackSpeed
///     currentTime += delta
///     while eventIndex[currentEventIndex].elapsed <= currentTime {
///         emit(eventIndex[currentEventIndex])
///         currentEventIndex += 1
///     }
/// }
/// ```
///
/// ## 线程要求
/// 标记为 `@MainActor`，所有方法必须在主线程调用。
///
/// ## 关联组件
/// - `SessionRecorder`: 生成录制文件
/// - `SwiftTermView`: 接收 onOutput 回调显示终端内容
@Observable
@MainActor
final class SessionPlayer {

    // MARK: - 回放状态枚举

    /// 回放状态
    enum PlaybackState: Equatable {
        /// 空闲（未加载或已停止）
        case idle
        /// 正在播放
        case playing
        /// 已暂停
        case paused
        /// 播放完毕（所有事件已发射）
        case finished
    }

    // MARK: - 公开属性

    /// 当前回放状态（只读）
    private(set) var state: PlaybackState = .idle
    /// 当前回放进度时间（秒），受 playbackSpeed 影响
    private(set) var currentTime: TimeInterval = 0
    /// 录制总时长（秒），由最后一个事件的 elapsed 决定
    private(set) var totalDuration: TimeInterval = 0
    /// 已加载的录制文件头信息
    private(set) var header: AsciicastHeader?

    /// 回放速度倍数（1.0 = 原速，2.0 = 二倍速，0.5 = 半速）
    var playbackSpeed: Double = 1.0
    /// 终端输出回调：回放 "o" 类型事件时触发，参数为输出文本
    var onOutput: ((String) -> Void)?
    /// 终端尺寸变更回调：回放 "r" 类型事件时触发，参数为 (列数, 行数)
    var onResize: ((Int, Int) -> Void)?
    /// 终端重置回调：seek 操作前触发，用于清空终端内容
    var onResetTerminal: (() -> Void)?

    // MARK: - 私有属性

    /// 事件索引数组，按 elapsed 时间升序排列
    private var eventIndex: [AsciicastEventIndex] = []
    /// 下一个待发射事件的索引（追踪回放进度）
    private var currentEventIndex = 0
    /// 回放驱动定时器（60fps）
    private var playbackTimer: Timer?
    /// 上一次 tick 的真实时间，用于计算帧间时间差
    private var lastTickTime: Date?
    /// 当前录制文件路径
    private var recordingFileURL: URL?
    /// 回放读取用的文件句柄
    private var playbackFileHandle: FileHandle?

    // MARK: - 文件加载

    /// 加载 asciicast v2 录制文件
    ///
    /// 解析流程：
    /// 1. 使用行读取器流式扫描文件
    /// 2. 第一行解析为 Header（JSON 对象）
    /// 3. 后续行解析为 Event 元信息并建立索引
    /// 4. 计算总时长（最后一个事件的 elapsed）
    /// 5. 重置回放状态
    ///
    /// - Parameter filePath: 录制文件的完整路径
    func load(filePath: String) {
        try? playbackFileHandle?.close()
        playbackFileHandle = nil
        recordingFileURL = URL(fileURLWithPath: filePath)
        header = nil

        guard let url = recordingFileURL, let reader = FileLineReader(url: url) else {
            return
        }
        defer { reader.close() }

        var parsedHeader = false
        eventIndex = []

        while let item = reader.nextLine() {
            let trimmed = item.line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if !parsedHeader {
                if let headerData = trimmed.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any] {
                    header = AsciicastHeader(
                        version: json["version"] as? Int ?? 2,
                        width: json["width"] as? Int ?? 80,
                        height: json["height"] as? Int ?? 24,
                        timestamp: json["timestamp"] as? Int ?? 0,
                        title: json["title"] as? String ?? ""
                    )
                }
                parsedHeader = true
                continue
            }

            if let info = parseEventInfo(trimmed) {
                eventIndex.append(
                    AsciicastEventIndex(
                        elapsed: info.elapsed,
                        type: info.type,
                        offset: item.offset,
                        length: item.length
                    )
                )
            }
        }

        // 总时长为最后一个事件的时间戳
        totalDuration = eventIndex.last?.elapsed ?? 0
        // 重置回放状态
        state = .idle
        currentTime = 0
        currentEventIndex = 0

        if let url = recordingFileURL {
            playbackFileHandle = try? FileHandle(forReadingFrom: url)
        }
    }

    // MARK: - 回放控制

    /// 开始或恢复播放
    ///
    /// 如果当前状态为 finished，会自动从头开始播放。
    /// 启动 60fps 的定时器驱动回放。
    func play() {
        guard !eventIndex.isEmpty else { return }

        // 如果已播放完毕，重置到起点
        if state == .finished {
            currentTime = 0
            currentEventIndex = 0
        }

        state = .playing
        // 记录当前真实时间作为 tick 基准
        lastTickTime = Date()
        startTimer()
    }

    /// 暂停播放
    ///
    /// 停止定时器，保留当前进度。可通过 `play()` 恢复。
    func pause() {
        guard state == .playing else { return }
        state = .paused
        stopTimer()
    }

    /// 切换播放/暂停状态
    ///
    /// 便捷方法，根据当前状态自动选择播放或暂停。
    func togglePlayPause() {
        switch state {
        case .playing:
            pause()
        case .paused, .idle, .finished:
            play()
        }
    }

    /// 跳转到指定时间点
    ///
    /// seek 算法：
    /// 1. 停止当前定时器
    /// 2. 将 currentTime 设置为目标时间（限制在 [0, totalDuration] 范围内）
    /// 3. 调用 onResetTerminal 清空终端（因为终端状态是有状态的）
    /// 4. 从头遍历事件数组，将所有 elapsed <= currentTime 的事件重新发射
    /// 5. 如果之前在播放中，恢复定时器继续播放
    ///
    /// 注意：这种"从头重放"的策略保证了终端状态的完全正确性，
    /// 但对于很长的录制文件可能有一定性能开销。
    ///
    /// - Parameter time: 目标时间（秒）
    func seek(to time: TimeInterval) {
        let wasPlaying = state == .playing
        stopTimer()

        // 限制时间范围在 [0, totalDuration]
        currentTime = max(0, min(time, totalDuration))

        // 清空终端内容，准备从头重放
        onResetTerminal?()

        // 重置事件索引到起点
        currentEventIndex = 0

        // 从头遍历，重放所有 elapsed <= currentTime 的事件
        // 这保证了终端在目标时间点的状态完全正确
        while currentEventIndex < eventIndex.count && eventIndex[currentEventIndex].elapsed <= currentTime {
            let event = eventIndex[currentEventIndex]
            emitEvent(event)
            currentEventIndex += 1
        }

        // 根据之前的状态决定是否继续播放
        if wasPlaying {
            state = .playing
            lastTickTime = Date()
            startTimer()
        } else {
            // 如果之前不在播放，设置为暂停或完成状态
            state = currentEventIndex >= eventIndex.count ? .finished : .paused
        }
    }

    /// 立即显示所有事件（无时间延迟）
    ///
    /// 跳过时间模拟，直接按顺序发射所有事件。
    /// 适用于"跳到结尾"或"查看最终状态"的场景。
    func displayAll() {
        guard !eventIndex.isEmpty else { return }
        stopTimer()

        // 清空终端
        onResetTerminal?()

        // 按顺序发射所有事件（无时间延迟）
        for event in eventIndex {
            emitEvent(event)
        }

        // 更新状态到完成
        currentTime = totalDuration
        currentEventIndex = eventIndex.count
        state = .finished
    }

    /// 停止回放并重置到初始状态
    func stop() {
        stopTimer()
        state = .idle
        currentTime = 0
        currentEventIndex = 0
    }

    // MARK: - 私有方法

    /// 解析事件元信息（elapsed/type）
    private func parseEventInfo(_ line: String) -> (elapsed: TimeInterval, type: String)? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              json.count >= 2,
              let elapsed = json[0] as? Double,
              let type = json[1] as? String else {
            return nil
        }
        return (elapsed, type)
    }

    /// 启动回放驱动定时器
    ///
    /// 使用 60fps（约 16.67ms 间隔）的 Timer 驱动回放。
    /// 高帧率确保事件发射的时间精度和回放的流畅性。
    /// Timer 回调通过 Task { @MainActor } 确保在主线程执行。
    private func startTimer() {
        // 60fps 定时器，确保流畅的回放体验
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    /// 停止回放定时器并清理状态
    private func stopTimer() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        lastTickTime = nil
    }

    /// 定时器 tick 回调（每帧调用一次）
    ///
    /// 回放核心算法：
    /// 1. 计算距上次 tick 的真实时间差（delta）
    /// 2. 将 delta 乘以播放速度倍数得到虚拟时间增量
    /// 3. 将虚拟时间增量累加到 currentTime
    /// 4. 以 while 循环发射所有 elapsed <= currentTime 的事件
    ///    （while 循环确保即使一帧内跨越了多个事件也不会遗漏）
    /// 5. 检查是否所有事件已发射完毕，若是则切换到 finished 状态
    private func tick() {
        guard state == .playing, let lastTick = lastTickTime else { return }

        let now = Date()
        // 计算虚拟时间增量：真实时间差 * 播放速度
        let delta = now.timeIntervalSince(lastTick) * playbackSpeed
        lastTickTime = now
        currentTime += delta

        // 连续发射所有到期事件（elapsed <= currentTime）
        while currentEventIndex < eventIndex.count && eventIndex[currentEventIndex].elapsed <= currentTime {
            let event = eventIndex[currentEventIndex]
            emitEvent(event)
            currentEventIndex += 1
        }

        // 检查是否播放完毕
        if currentEventIndex >= eventIndex.count {
            state = .finished
            stopTimer()
        }
    }

    /// 发射单个事件
    ///
    /// 根据事件类型调用对应的回调：
    /// - "o"（输出）：调用 onOutput 回调，将文本传递给终端视图显示
    /// - "r"（尺寸变更）：解析 "列数x行数" 格式，调用 onResize 回调
    /// - "i"（输入）及其他类型：忽略（回放时不需要模拟用户输入）
    ///
    /// - Parameter event: 要发射的事件
    private func emitEvent(_ event: AsciicastEventIndex) {
        switch event.type {
        case "o":
            // 终端输出事件：传递给终端视图渲染
            if let data = readEventData(event) {
                onOutput?(data)
            }
        case "r":
            // 终端尺寸变更事件：解析 "120x40" 格式
            if let data = readEventData(event) {
                let parts = data.split(separator: "x")
                if parts.count == 2, let cols = Int(parts[0]), let rows = Int(parts[1]) {
                    onResize?(cols, rows)
                }
            }
        default:
            // 输入事件（"i"）在回放时忽略，不需要模拟用户输入
            break
        }
    }

    /// 读取并解析事件数据内容
    private func readEventData(_ event: AsciicastEventIndex) -> String? {
        guard let line = readLine(at: event) else { return nil }
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              json.count >= 3,
              let eventData = json[2] as? String else {
            return nil
        }
        return eventData
    }

    /// 按文件偏移读取单行文本
    private func readLine(at event: AsciicastEventIndex) -> String? {
        guard let handle = playbackFileHandle else { return nil }
        handle.seek(toFileOffset: event.offset)
        let data = handle.readData(ofLength: event.length)
        guard !data.isEmpty else { return nil }

        var trimmedData = data
        if trimmedData.last == 0x0A {
            trimmedData.removeLast()
        }
        if trimmedData.last == 0x0D {
            trimmedData.removeLast()
        }
        return String(data: trimmedData, encoding: .utf8)
    }
}
