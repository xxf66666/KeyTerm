//
//  SessionRecorder.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================================
// 终端会话录制器模块
// ============================================================================
// 本文件实现了终端会话的录制功能，将终端的输入/输出数据以
// asciicast v2 格式（JSON Lines）持久化到文件。
//
// asciicast v2 格式说明：
//   - 文件格式：JSON Lines（每行一个 JSON 对象/数组）
//   - 第一行为 Header（JSON 对象），包含版本、终端尺寸、时间戳、标题
//   - 后续每行为一个 Event（JSON 数组），格式为 [elapsed, type, data]
//     - elapsed: 距录制开始的秒数（浮点数，精确到微秒）
//     - type: 事件类型，"o" = 输出, "i" = 输入, "r" = 终端尺寸变更
//     - data: 事件数据（字符串，JSON 转义）
//
// Header 示例：
//   {"version":2,"width":80,"height":24,"timestamp":1706601600,"title":"myserver"}
//
// Event 示例：
//   [0.123456, "o", "Hello World\r\n"]
//   [1.500000, "i", "ls\r"]
//   [2.000000, "r", "120x40"]
//
// 缓冲刷新机制：
//   - 写入操作不直接写磁盘，而是先写入内存缓冲区（buffer）
//   - 当缓冲区大小达到阈值（4KB）时自动刷新到磁盘
//   - 同时有一个定时器（200ms 间隔）定期刷新，确保数据不会长时间滞留内存
//   - 停止录制时会执行最后一次强制刷新
//   - 这种设计平衡了写入性能和数据及时性
//
// 线程模型：
//   - 标记为 @unchecked Sendable，通过专用串行队列保证线程安全
//   - 所有文件 I/O 和缓冲区操作都在 com.keyterm.recorder 队列上执行
//   - 外部可从任意线程调用 recordOutput/recordInput/recordResize
// ============================================================================

import Foundation

// MARK: - 终端会话录制器

/// 终端会话录制器，以 asciicast v2 格式记录终端会话数据
///
/// 将终端的输入、输出和尺寸变更事件以 JSON Lines 格式写入文件。
/// 录制的文件可用于 `SessionPlayer` 回放，也兼容 asciinema 播放器。
///
/// ## 使用流程
/// 1. 创建实例，传入录制 ID、文件路径、终端尺寸等参数
/// 2. 调用 `start()` 开始录制
/// 3. 在终端 I/O 回调中调用 `recordOutput/recordInput/recordResize`
/// 4. 调用 `stop()` 停止录制，获取时长和文件大小
///
/// ## 线程安全
/// 标记为 `@unchecked Sendable`，内部通过串行 DispatchQueue 保证线程安全。
/// 外部可从任意线程安全调用所有公开方法。
///
/// ## 关联组件
/// - `SessionPlayer`: 回放录制文件
/// - `SSHSession`: 在终端 I/O 回调中触发录制
final class SessionRecorder: @unchecked Sendable {

    // MARK: - 属性

    /// 录制记录的唯一标识符
    private let recordingId: UUID
    /// 录制文件的完整路径
    let filePath: String
    /// 专用串行队列，所有文件 I/O 操作在此队列上串行执行
    private let queue = DispatchQueue(label: "com.keyterm.recorder", qos: .utility)
    /// 文件写入句柄
    private var fileHandle: FileHandle?
    /// 录制开始的时间戳，用于计算事件的相对时间
    private var startTime: Date?
    /// 写入缓冲区，累积数据后批量写入磁盘以提高性能
    private var buffer = Data()
    /// 定期刷新缓冲区的定时器
    private var flushTimer: DispatchSourceTimer?
    /// 标记 Header 是否已写入（防止重复写入或在 Header 之前写入事件）
    private var headerWritten = false

    /// 当前终端列数（宽度），会随 resize 事件更新
    private var cols: Int
    /// 当前终端行数（高度），会随 resize 事件更新
    private var rows: Int

    /// 录制标题，通常为主机显示名称
    private let hostTitle: String

    /// 是否正在录制
    private(set) var isRecording = false

    /// 缓冲区刷新阈值：累积达到 4KB 时触发一次磁盘写入
    private static let bufferThreshold = 4096 // 4KB
    /// 定时刷新间隔：每 200ms 检查并刷新一次缓冲区
    /// 确保即使数据量不大，也不会长时间滞留在内存中
    private static let flushInterval: TimeInterval = 0.2

    // MARK: - 初始化

    /// 初始化录制器
    /// - Parameters:
    ///   - recordingId: 录制记录的唯一标识符
    ///   - filePath: 录制文件的保存路径
    ///   - cols: 终端初始列数（宽度）
    ///   - rows: 终端初始行数（高度）
    ///   - hostTitle: 录制标题（用于 asciicast Header 的 title 字段）
    init(recordingId: UUID, filePath: String, cols: Int, rows: Int, hostTitle: String) {
        self.recordingId = recordingId
        self.filePath = filePath
        self.cols = cols
        self.rows = rows
        self.hostTitle = hostTitle
    }

    // MARK: - 录制控制

    /// 开始录制
    ///
    /// 在串行队列上异步执行以下操作：
    /// 1. 创建录制文件
    /// 2. 打开文件写入句柄
    /// 3. 记录起始时间
    /// 4. 写入 asciicast v2 Header（版本、终端尺寸、时间戳、标题）
    /// 5. 启动定时刷新定时器
    func start() {
        queue.async { [self] in
            guard !isRecording else { return }

            // 创建空文件
            FileManager.default.createFile(atPath: filePath, contents: nil)
            guard let handle = FileHandle(forWritingAtPath: filePath) else {
                print("[SessionRecorder] Failed to open file for writing: \(filePath)")
                return
            }
            fileHandle = handle
            startTime = Date()
            isRecording = true
            headerWritten = false

            // 写入 asciicast v2 Header
            writeHeader()

            // 启动定期刷新定时器
            startFlushTimer()
        }
    }

    /// 停止录制并返回录制统计信息
    ///
    /// 在串行队列上同步执行以下操作：
    /// 1. 标记录制结束
    /// 2. 取消定时刷新定时器
    /// 3. 强制刷新缓冲区中剩余的数据到磁盘
    /// 4. 计算录制时长和最终文件大小
    /// 5. 关闭文件句柄
    ///
    /// 使用 `queue.sync` 同步执行以确保返回值的正确性。
    ///
    /// - Returns: (duration: 录制时长秒数, fileSize: 文件大小字节数)
    func stop() -> (duration: TimeInterval, fileSize: Int64) {
        var result: (duration: TimeInterval, fileSize: Int64) = (0, 0)

        queue.sync { [self] in
            guard isRecording else { return }

            isRecording = false
            // 取消定时刷新
            flushTimer?.cancel()
            flushTimer = nil

            // 最后一次强制刷新，确保所有缓冲数据写入磁盘
            flushBuffer()

            // 计算录制统计信息
            if let start = startTime {
                result.duration = Date().timeIntervalSince(start)
            }
            if let handle = fileHandle {
                // offsetInFile 即文件当前写入位置，等于文件大小
                result.fileSize = Int64(handle.offsetInFile)
                handle.closeFile()
            }
            fileHandle = nil
        }

        return result
    }

    // MARK: - 录制事件

    /// 录制终端输出数据
    ///
    /// 将终端输出转换为 asciicast v2 的 "o" 类型事件。
    /// 事件时间戳为距录制开始的秒数。
    ///
    /// - Parameter data: 终端输出的原始二进制数据
    func recordOutput(_ data: Data) {
        guard isRecording, let text = String(data: data, encoding: .utf8) else { return }
        writeEvent(elapsed: elapsed, type: "o", data: text)
    }

    /// 录制用户输入数据
    ///
    /// 将用户输入转换为 asciicast v2 的 "i" 类型事件。
    ///
    /// - Parameter data: 用户输入的原始二进制数据
    func recordInput(_ data: Data) {
        guard isRecording, let text = String(data: data, encoding: .utf8) else { return }
        writeEvent(elapsed: elapsed, type: "i", data: text)
    }

    /// 录制终端尺寸变更
    ///
    /// 将终端 resize 事件转换为 asciicast v2 的 "r" 类型事件。
    /// 同时更新内部记录的终端尺寸。
    /// 数据格式为 "列数x行数"（如 "120x40"）。
    ///
    /// - Parameters:
    ///   - cols: 新的列数（宽度）
    ///   - rows: 新的行数（高度）
    func recordResize(cols: Int, rows: Int) {
        guard isRecording else { return }
        self.cols = cols
        self.rows = rows
        writeEvent(elapsed: elapsed, type: "r", data: "\(cols)x\(rows)")
    }

    // MARK: - 私有方法

    /// 计算距录制开始的秒数（用于事件时间戳）
    private var elapsed: TimeInterval {
        guard let start = startTime else { return 0 }
        return Date().timeIntervalSince(start)
    }

    /// 写入 asciicast v2 Header
    ///
    /// Header 是 JSON 对象，包含以下字段：
    /// - version: 固定为 2（asciicast v2 格式）
    /// - width: 终端列数
    /// - height: 终端行数
    /// - timestamp: Unix 时间戳（录制开始时间）
    /// - title: 录制标题
    ///
    /// 写入缓冲区后追加换行符（0x0A），符合 JSON Lines 格式要求。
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
            // 追加换行符（LF，0x0A），JSON Lines 格式要求每行以换行结尾
            line.append(contentsOf: [0x0A])
            buffer.append(line)
            headerWritten = true
        }
    }

    /// 写入一个事件到缓冲区
    ///
    /// 事件格式为 asciicast v2 的 JSON 数组：[elapsed, "type", "data"]
    /// - elapsed 使用 6 位小数的浮点数格式，精确到微秒
    /// - data 中的特殊字符（引号、反斜杠、控制字符）需要 JSON 转义
    ///
    /// 写入缓冲区后检查是否达到阈值（4KB），达到则触发刷新到磁盘。
    ///
    /// - Parameters:
    ///   - elapsed: 距录制开始的秒数
    ///   - type: 事件类型（"o"/"i"/"r"）
    ///   - data: 事件数据字符串
    private func writeEvent(elapsed: TimeInterval, type: String, data: String) {
        queue.async { [self] in
            guard isRecording, headerWritten else { return }

            // 手动 JSON 转义以获得比 JSONSerialization 更好的性能
            let escaped = escapeJSON(data)
            // 构建 asciicast v2 事件行：[时间, "类型", "数据"]\n
            let line = "[\(String(format: "%.6f", elapsed)), \"\(type)\", \"\(escaped)\"]\n"
            if let lineData = line.data(using: .utf8) {
                buffer.append(lineData)

                // 缓冲区达到阈值时触发刷新
                if buffer.count >= Self.bufferThreshold {
                    flushBuffer()
                }
            }
        }
    }

    /// 将缓冲区数据刷新到磁盘
    ///
    /// 必须在 queue（串行队列）上调用。
    /// 写入后清空缓冲区，保留已分配的内存容量以减少后续分配开销。
    private func flushBuffer() {
        // 前置条件：缓冲区非空且文件句柄有效
        guard !buffer.isEmpty, let handle = fileHandle else { return }
        handle.write(buffer)
        // 清空数据但保留容量，避免频繁的内存分配/释放
        buffer.removeAll(keepingCapacity: true)
    }

    /// 启动定期刷新定时器
    ///
    /// 使用 GCD Timer Source 在录制队列上定期触发缓冲区刷新。
    /// 间隔为 200ms，确保即使输出速率低于缓冲区阈值，
    /// 数据也不会在内存中停留超过 200ms。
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

    /// JSON 字符串转义
    ///
    /// 手动实现 JSON 转义以获得比 JSONSerialization 更好的性能。
    /// 需要转义的字符：
    /// - `"` → `\"`（双引号）
    /// - `\` → `\\`（反斜杠）
    /// - 换行 → `\n`
    /// - 回车 → `\r`
    /// - 制表符 → `\t`
    /// - 其他控制字符（Unicode 码点 < 0x20）→ `\uXXXX` 格式
    ///
    /// - Parameter string: 需要转义的原始字符串
    /// - Returns: 转义后的字符串，可直接嵌入 JSON 字符串字面量
    private func escapeJSON(_ string: String) -> String {
        var result = ""
        // 预分配容量以减少动态扩容次数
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
                // 其他控制字符使用 \uXXXX 格式转义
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
