//
//  RecordingPlayerView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// 录制播放器视图（日志模式）
//
// 本文件实现终端会话录制的日志回放功能，包含两个主要组件：
//
// 1. RecordingLogEntry：日志条目数据模型
//    - 表示解析后的单条日志记录（输入/输出/窗口调整）
//
// 2. RecordingLogView：日志内容渲染视图
//    - 解析 asciicast v2 格式的 .cast 录制文件
//    - 使用状态机将原始事件流转换为可读的命令/输出日志
//    - 以时间戳、类型标签、内容三列布局展示日志
//
// 文件格式说明（asciicast v2）：
// - 第一行：JSON 头部（含 timestamp、width、height 等元数据）
// - 后续行：JSON 数组格式的事件 [elapsed, type, data]
//   - type "o"：输出事件
//   - type "i"：输入事件
//   - type "r"：窗口调整事件
//
// 依赖关系：
// - 被 RecordingDetailView 使用
// ============================================================

import SwiftUI

// MARK: - 日志条目数据模型

/// 录制日志条目
///
/// 表示从 .cast 文件解析出的单条日志记录，包含时间戳、类型和内容。
/// 用于 `RecordingLogView` 的列表渲染。
///
/// 遵循 `Identifiable` 协议，使用 UUID 作为唯一标识。
struct RecordingLogEntry: Identifiable {
    /// 唯一标识符
    let id = UUID()

    /// 事件发生的绝对时间戳
    let timestamp: Date

    /// 日志条目类型（输入/输出/窗口调整）
    let type: EntryType

    /// 日志内容文本（已去除 ANSI 转义序列）
    let content: String

    /// 日志条目类型枚举
    ///
    /// 定义三种日志类型及其显示属性（标签文本和颜色）。
    enum EntryType {
        /// 用户输入的命令
        case input
        /// 终端输出内容
        case output
        /// 终端窗口大小调整事件
        case resize

        /// 类型标签文本（用于日志行显示）
        var label: String {
            switch self {
            case .input: "INPUT"
            case .output: "OUTPUT"
            case .resize: "RESIZE"
            }
        }

        /// 类型对应的显示颜色
        var color: Color {
            switch self {
            case .input: .green      // 输入：绿色
            case .output: .primary   // 输出：默认前景色
            case .resize: .secondary // 窗口调整：次要颜色
            }
        }
    }
}

// MARK: - 录制日志视图

/// 录制日志内容渲染视图
///
/// 解析 asciicast v2 格式的 .cast 录制文件，将原始事件流
/// 通过状态机转换为可读的命令/输出日志，并以列表形式展示。
///
/// 日志行布局：时间戳(148pt) | 类型标签(56pt) | 内容（弹性宽度）
///
/// 线程要求：在主线程（@MainActor）上使用。
struct RecordingLogView: View {
    /// .cast 录制文件的本地路径
    let filePath: String

    /// 解析后的日志条目数组
    @State private var entries: [RecordingLogEntry] = []

    /// 是否正在加载和解析文件
    @State private var isLoading = true

    /// 时间戳格式化器（yyyy-MM-dd HH:mm:ss）
    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    var body: some View {
        Group {
            if isLoading {
                // 加载中显示进度指示器
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                // 解析结果为空时显示空状态
                emptyState
            } else {
                // 日志内容列表
                logContent
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .task { parseFile() }
    }

    // MARK: - 子视图

    /// 日志内容列表
    ///
    /// 使用 LazyVStack 高效渲染大量日志行。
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

    /// 无日志条目时的空状态视图
    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("No Log Entries")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 单行日志条目视图
    ///
    /// 三列布局：
    /// - 时间戳列（148pt，右对齐，等宽字体）
    /// - 类型标签列（56pt，居中，粗体等宽字体）
    /// - 内容列（弹性宽度，左对齐，支持文本选中）
    ///
    /// 输入类型的行有绿色微弱背景色以便区分。
    ///
    /// - Parameter entry: 日志条目数据
    /// - Returns: 日志行视图
    @ViewBuilder
    private func logRow(_ entry: RecordingLogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // 时间戳列
            Text(Self.timestampFormatter.string(from: entry.timestamp))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 148, alignment: .trailing)

            // 类型标签列
            Text(entry.type.label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(entry.type.color.opacity(0.7))
                .frame(width: 56)

            // 内容列（输入显示绿色，输出显示默认前景色）
            Text(entry.content)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(
                    entry.type == .input
                        ? Color.green
                        : Color.primary
                )
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        // 输入行添加浅绿色背景
        .background(entry.type == .input ? Color.green.opacity(0.04) : Color.clear)
    }

    // MARK: - 文件解析

    /// 解析 .cast 录制文件
    ///
    /// 读取 asciicast v2 格式文件并解析为日志条目：
    /// 1. 读取文件内容为 UTF-8 字符串
    /// 2. 解析第一行 JSON 头部，获取录制起始时间戳
    /// 3. 解析后续行的事件数组 [elapsed, type, data]
    /// 4. 通过状态机构建器将原始事件转换为结构化日志条目
    private func parseFile() {
        defer { isLoading = false }

        // 读取文件内容
        guard let data = FileManager.default.contents(atPath: filePath),
              let content = String(data: data, encoding: .utf8) else { return }

        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard lines.count > 1 else { return }

        // 解析头部（第 0 行）获取录制起始的 Unix 时间戳
        var baseTimestamp: TimeInterval = 0
        if let headerData = lines[0].data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
           let ts = json["timestamp"] as? Int {
            baseTimestamp = TimeInterval(ts)
        }

        // 解析事件行（跳过头部），提取 [经过时间, 类型, 数据]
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

        // 使用状态机构建器将原始事件转换为日志条目
        entries = Self.buildLogEntries(rawEvents, baseTimestamp: baseTimestamp)
    }

    // MARK: - 状态机日志构建器

    /// 从输出流构建日志条目，使用输入事件检测命令边界
    ///
    /// 核心策略：
    /// - 所有输出事件持续累积（包括回显、Tab 补全等）
    /// - 输入事件仅用于检测 Enter 键按下（命令边界）
    /// - 当新命令开始时（前一命令输出结束后的首次击键），
    ///   将累积的输出作为一个块进行刷新
    /// - 每个块在首个换行符处分割：
    ///   第一行 = 已执行的命令（INPUT），其余 = 命令结果（OUTPUT）
    /// - 这种方式能正确捕获 Tab 补全、方向键历史记录等，
    ///   因为终端回显包含了实际执行的命令
    ///
    /// 状态机三阶段：
    /// - `initial`：初始阶段（欢迎信息、首个提示符）
    /// - `typing`：用户正在输入
    /// - `afterEnter`：用户按下 Enter 后，等待命令输出
    ///
    /// - Parameter rawEvents: 原始事件数组 [(经过时间, 类型, 数据)]
    /// - Parameter baseTimestamp: 录制起始的 Unix 时间戳
    /// - Returns: 构建好的日志条目数组
    private static func buildLogEntries(
        _ rawEvents: [(TimeInterval, String, String)],
        baseTimestamp: TimeInterval
    ) -> [RecordingLogEntry] {
        /// 状态机阶段枚举
        enum Phase { case initial, typing, afterEnter }

        var phase: Phase = .initial
        /// 输出累积缓冲区
        var outputBuffer = ""
        /// 当前块的起始经过时间
        var blockStartElapsed: TimeInterval = 0
        /// Enter 键按下时的经过时间
        var enterElapsed: TimeInterval = 0
        var entries: [RecordingLogEntry] = []

        /// 刷新累积的输出缓冲区为日志块
        ///
        /// - initial 块 -> 单条 OUTPUT 条目（欢迎信息、首个提示符）
        /// - command 块 -> 在首个 \n 处分割：INPUT（命令）+ OUTPUT（结果）
        func flushBlock(isInitial: Bool) {
            // 去除 ANSI 转义序列并修剪空白
            let text = stripANSI(outputBuffer).trimmingCharacters(in: .whitespacesAndNewlines)
            outputBuffer = ""
            guard !text.isEmpty else { return }

            if isInitial {
                // 初始块作为纯输出处理（欢迎信息）
                entries.append(RecordingLogEntry(
                    timestamp: Date(timeIntervalSince1970: baseTimestamp + blockStartElapsed),
                    type: .output,
                    content: text
                ))
                return
            }

            // 命令块：第一行为已执行的命令，其余为输出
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
                // 无换行符 -> 无可见命令输出（如空的 Enter）
                entries.append(RecordingLogEntry(
                    timestamp: ts, type: .output, content: text
                ))
            }
        }

        // 遍历所有原始事件，驱动状态机
        for (elapsed, type, data) in rawEvents {
            switch type {

            // -- 输出事件：始终累积到缓冲区 --
            case "o":
                if outputBuffer.isEmpty { blockStartElapsed = elapsed }
                outputBuffer += data

            // -- 输入事件：检测 Enter 键以确定命令边界 --
            case "i":
                // 进入新命令阶段时，刷新前一个块
                if phase == .initial {
                    flushBlock(isInitial: true)
                    phase = .typing
                } else if phase == .afterEnter {
                    flushBlock(isInitial: false)
                    phase = .typing
                }

                // 检测输入中是否包含 Enter 键（\r 或 \n）
                if data.contains(where: { $0 == "\r" || $0 == "\n" }) {
                    enterElapsed = elapsed
                    phase = .afterEnter
                }

            // -- 窗口调整事件 --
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

        // 刷新剩余的缓冲区内容
        flushBlock(isInitial: phase == .initial)

        return entries
    }

    // MARK: - 文本辅助工具

    /// 去除 ANSI 转义序列并规范化控制字符
    ///
    /// 处理步骤：
    /// 1. 移除 CSI 序列（ESC [ params letter）
    /// 2. 移除 OSC 序列（ESC ] ... BEL）
    /// 3. 移除字符集切换序列（ESC ( 或 ESC )）
    /// 4. 移除其他 ESC + 单字符序列
    /// 5. 移除 BEL 字符（Tab 补全响铃）
    /// 6. 规范化换行符（\r\n -> \n, \r -> \n）
    /// 7. 合并连续换行符
    ///
    /// - Parameter text: 包含 ANSI 转义序列的原始文本
    /// - Returns: 清理后的纯文本
    private static func stripANSI(_ text: String) -> String {
        var s = text
        // CSI: ESC [ 参数 字母
        s = s.replacingOccurrences(of: "\\x{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        // OSC: ESC ] ... BEL
        s = s.replacingOccurrences(of: "\\x{1B}\\][^\\x{07}]*\\x{07}", with: "", options: .regularExpression)
        // 字符集切换: ESC ( 或 ESC )
        s = s.replacingOccurrences(of: "\\x{1B}[()].", with: "", options: .regularExpression)
        // 其他 ESC + 单字符
        s = s.replacingOccurrences(of: "\\x{1B}.", with: "", options: .regularExpression)
        // 移除 BEL 字符（Tab 补全响铃）
        s = s.replacingOccurrences(of: "\u{07}", with: "")
        // 规范化换行符
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        s = s.replacingOccurrences(of: "\r", with: "\n")
        // 合并连续换行符
        s = s.replacingOccurrences(of: "\\n{2,}", with: "\n", options: .regularExpression)
        return s
    }
}
