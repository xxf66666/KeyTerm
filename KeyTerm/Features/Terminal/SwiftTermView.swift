//
//  SwiftTermView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

// ============================================================================
// 终端视图模块
// ----------------------------------------------------------------------------
// 本文件是 KeyTerm 的终端渲染核心，负责：
// 1. 封装 SwiftTerm 库的 TerminalView，提供自定义的复制/粘贴和事件处理
// 2. 通过 NSViewRepresentable 将 AppKit 终端视图桥接到 SwiftUI
// 3. 管理键盘（Cmd+C/V）和鼠标事件监听器
// 4. 实现终端代理（TerminalViewDelegate），处理终端尺寸变化、用户输入、
//    链接打开、剪贴板操作等回调
//
// 数据流：
//   用户输入 → SwiftTermView → SSHSession.write() → PTYController → SSH 进程
//   SSH 输出 → PTYController → SSHSession.onOutput → SwiftTermView.feed()
//
// 线程说明：
//   - KeyTermTerminalView 运行在主线程（UI 层）
//   - SSHSession.onOutput 回调已在 MainActor 上，无需额外线程调度
//
// 关联组件：SSHSession（SSH 会话管理）、PTYController（伪终端控制）、
//           TerminalTheme（终端主题配色）
// ============================================================================

import SwiftUI
import SwiftTerm

// MARK: - 自定义终端视图子类

/// 自定义终端视图，继承自 SwiftTerm 的 `TerminalView`
///
/// 在 SwiftTerm 原生功能基础上，提供以下增强：
/// - **事件监听器**：全局监听 Cmd+C（复制）、Cmd+V（粘贴）和鼠标事件
/// - **增强的复制逻辑**：支持 `getSelection()` 失败时的回退选区提取策略
/// - **ZStack 兼容**：通过 `hitTest` 确保多终端堆叠时只有目标终端响应鼠标事件
/// - **调试日志**：DEBUG 模式下输出详细的选区和事件调试信息
///
/// - Note: 使用 `installEventMonitors()` 安装事件监听器，
///   `removeEventMonitors()` 卸载。生命周期与视图绑定。
class KeyTermTerminalView: TerminalView {

    /// 键盘按键事件监听器引用（Cmd+C / Cmd+V）
    private var keyDownMonitor: Any?

    /// 鼠标事件监听器引用（左键点击/拖拽/释放）
    private var mouseMonitor: Any?

    // MARK: - 调试工具方法

    /// 输出调试日志（仅 DEBUG 模式生效）
    ///
    /// - Parameter message: 日志消息内容
    fileprivate func debugLog(_ message: String) {
        #if DEBUG
        print("[KeyTerm][TerminalDebug] \(message)")
        #endif
    }

    /// 输出当前选区状态的调试快照
    ///
    /// 包含选区信息（起止位置、模式）、NSRange 范围、终端缓冲区参数等。
    /// 仅在 DEBUG 模式下执行。
    ///
    /// - Parameter context: 调试上下文描述（如 "Cmd+C"、"mouseUp"）
    private func debugSelectionSnapshot(_ context: String) {
        #if DEBUG
        let selectionInfo = selectionDebugInfo()
        let range = selectedRange()
        let rangeText = (range.location == NSNotFound || range.length == 0) ? "empty" : "loc=\(range.location) len=\(range.length)"
        let bufferInfo = "cols=\(terminal.cols) rows=\(terminal.rows) yDisp=\(terminal.buffer.yDisp)"
        debugLog("\(context) selectionInfo=\(selectionInfo) selectedRange=\(rangeText) \(bufferInfo)")
        #endif
    }

    /// 通过 Mirror 反射获取父类 `selection` 属性的调试信息
    ///
    /// 由于 SwiftTerm 的 `selection` 属性不直接暴露，使用反射机制读取其内部状态。
    ///
    /// - Returns: 包含选区关键字段的字典（如 _active、start、end 等）
    private func selectionDebugInfo() -> [String: String] {
        var mirror: Mirror? = Mirror(reflecting: self)
        // 沿继承链向上查找 selection 属性
        while let current = mirror {
            for child in current.children {
                if child.label == "selection" {
                    return selectionFields(from: child.value)
                }
            }
            mirror = current.superclassMirror
        }
        return [:]
    }

    /// 从 selection 对象中提取关键字段
    ///
    /// - Parameter selection: 通过反射获取的 selection 对象
    /// - Returns: 包含指定字段名和值的字典
    private func selectionFields(from selection: Any) -> [String: String] {
        // 只提取我们关心的调试字段
        let desiredKeys: Set<String> = [
            "_active",
            "start",
            "end",
            "hasSelectionRange",
            "selectionMode",
            "selectingRows",
            "pivot"
        ]
        var fields: [String: String] = [:]
        for child in Mirror(reflecting: selection).children {
            guard let label = child.label, desiredKeys.contains(label) else { continue }
            fields[label] = String(describing: child.value)
        }
        return fields
    }

    // MARK: - 第一响应者判断

    /// 判断当前窗口的第一响应者是否在终端视图内
    ///
    /// 用于确定 Cmd+V 粘贴操作是否应该由本终端处理。
    /// 检查三种情况：响应者就是自身、响应者是子视图、自身是响应者的后代。
    ///
    /// - Returns: `true` 表示第一响应者在终端视图层级内
    private func isFirstResponderWithinTerminal() -> Bool {
        guard let window = window, let responderView = window.firstResponder as? NSView else { return false }
        // 情况 1：响应者就是终端视图本身
        if responderView === self {
            return true
        }
        // 情况 2：响应者是终端视图的子视图
        if responderView.isDescendant(of: self) {
            return true
        }
        // 情况 3：终端视图是响应者的后代（嵌套场景）
        return self.isDescendant(of: responderView)
    }

    // MARK: - 剪贴板操作

    /// 将当前选区文本复制到系统剪贴板
    ///
    /// - Returns: 复制的文本长度，如果没有选区则返回 `nil`
    private func copySelectionToPasteboard() -> Int? {
        guard let selectedText = selectionTextForCopy(), !selectedText.isEmpty else { return nil }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(selectedText, forType: .string)
        return selectedText.count
    }

    /// 获取用于复制的选区文本（含回退策略）
    ///
    /// 优先使用 SwiftTerm 原生的 `getSelection()` 方法，
    /// 如果返回为空，则依次尝试基于行数和列数步长的回退方案。
    ///
    /// 回退策略：
    /// 1. `getSelection()` — SwiftTerm 原生 API
    /// 2. `fallbackSelectionText(stride: rows)` — 使用终端行数作为步长
    /// 3. `fallbackSelectionText(stride: cols)` — 使用终端列数作为步长
    ///
    /// - Returns: 选区文本，如果完全无法获取则返回 `nil`
    private func selectionTextForCopy() -> String? {
        // 优先尝试 SwiftTerm 原生选区获取
        if let selectedText = getSelection(), !selectedText.isEmpty {
            return selectedText
        }
        // 回退方案 1：使用终端行数作为步长计算选区
        let range = selectedRange()
        if let fallback = fallbackSelectionText(for: range, stride: terminal.rows) {
            debugLog("fallback selection using stride=rows length=\(fallback.count)")
            return fallback
        }
        // 回退方案 2：使用终端列数作为步长计算选区
        if let fallback = fallbackSelectionText(for: range, stride: terminal.cols) {
            debugLog("fallback selection using stride=cols length=\(fallback.count)")
            return fallback
        }
        return nil
    }

    /// 基于 NSRange 和步长从终端缓冲区提取选区文本（回退方案）
    ///
    /// 当 SwiftTerm 原生 `getSelection()` 失败时使用此方法。
    /// 将 `NSRange.location` 按步长转换为 (行, 列) 坐标，
    /// 然后从缓冲区文本中切片提取对应区域。
    ///
    /// - Parameter range: 选区的 NSRange（由 `selectedRange()` 返回）
    /// - Parameter stride: 用于坐标转换的步长（行数或列数）
    /// - Returns: 提取的文本，如果参数无效则返回 `nil`
    private func fallbackSelectionText(for range: NSRange, stride: Int) -> String? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        guard stride > 0 else { return nil }
        // 从终端活动缓冲区获取完整文本
        let bufferData = terminal.getBufferAsData(kind: .active, encoding: .utf8)
        guard let bufferText = String(data: bufferData, encoding: .utf8) else { return nil }
        // 按换行符分割为行数组
        var lines = bufferText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        // 移除末尾空行（分割产物）
        if lines.last == "" {
            lines.removeLast()
        }

        // 将线性位置转换为 (行, 列) 坐标
        let start = positionFromRangeLocation(range.location, stride: stride)
        let end = positionFromRangeLocation(range.location + range.length, stride: stride)
        guard start.row >= 0, end.row >= 0 else { return nil }
        guard start.row < lines.count, end.row < lines.count else { return nil }

        /// 从指定行中切出 [startCol, endCol) 范围的子串
        func sliceLine(_ line: String, startCol: Int, endCol: Int) -> String {
            let clampedStart = max(0, min(startCol, line.count))
            let clampedEnd = max(clampedStart, min(endCol, line.count))
            let startIndex = line.index(line.startIndex, offsetBy: clampedStart)
            let endIndex = line.index(line.startIndex, offsetBy: clampedEnd)
            return String(line[startIndex..<endIndex])
        }

        // 选区在同一行内
        if start.row == end.row {
            return sliceLine(lines[start.row], startCol: start.col, endCol: end.col)
        }

        // 选区跨多行：拼接首行剩余 + 中间完整行 + 末行起始部分
        var parts: [String] = []
        parts.append(sliceLine(lines[start.row], startCol: start.col, endCol: lines[start.row].count))
        if end.row > start.row + 1 {
            parts.append(contentsOf: lines[(start.row + 1)..<end.row])
        }
        parts.append(sliceLine(lines[end.row], startCol: 0, endCol: end.col))
        return parts.joined(separator: "\n")
    }

    /// 将线性位置转换为 (行, 列) 坐标
    ///
    /// - Parameter location: 线性位置（NSRange.location）
    /// - Parameter stride: 步长（每行的字符宽度）
    /// - Returns: 包含 col 和 row 的 Position 结构
    private func positionFromRangeLocation(_ location: Int, stride: Int) -> Position {
        let row = location / stride
        let col = location % stride
        return Position(col: col, row: row)
    }

    // MARK: - 事件监听器管理

    /// 安装全局键盘和鼠标事件监听器
    ///
    /// 监听以下事件：
    /// - **Cmd+C**：复制选区文本到剪贴板（如有选区则拦截，否则传递给响应链）
    /// - **Cmd+V**：从剪贴板粘贴文本到终端（仅当终端是第一响应者时拦截）
    /// - **鼠标左键**：处理点击聚焦和选区状态跟踪（支持 ZStack 中多终端堆叠）
    ///
    /// - Note: 使用 `NSEvent.addLocalMonitorForEvents` 注册全局监听器，
    ///   返回 `nil` 表示拦截事件，返回 `event` 表示继续传递。
    /// - Important: 必须在 `removeEventMonitors()` 中清理，避免内存泄漏。
    func installEventMonitors() {
        // 防止重复安装
        guard keyDownMonitor == nil else { return }
        debugLog("installEventMonitors")

        // 键盘事件监听器：处理 Cmd+C 和 Cmd+V
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            // 仅在所属窗口是关键窗口时处理
            guard let window = self.window, window.isKeyWindow else { return event }
            // 仅处理包含 Command 修饰键的事件
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) else {
                return event
            }

            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c":
                // Cmd+C：尝试复制选区
                let selectionText = self.getSelection() ?? ""
                self.debugLog("Cmd+C keyDown selectionActive=\(self.selectionActive) selectionLength=\(selectionText.count)")
                self.debugSelectionSnapshot("Cmd+C")
                if let copiedLength = self.copySelectionToPasteboard() {
                    // 成功复制，拦截事件不再传递
                    self.debugLog("Cmd+C handled, copiedLength=\(copiedLength)")
                    return nil
                }
                // 无选区可复制，将事件传递给响应链
                self.debugLog("Cmd+C not handled, passing to responder")
                return event
            case "v":
                // Cmd+V：仅当终端是第一响应者时处理粘贴
                guard self.isFirstResponderWithinTerminal() else { return event }
                self.debugLog("Cmd+V keyDown firstResponderWithinTerminal=true")
                self.paste(self)
                return nil // 拦截事件
            default:
                return event // 非 C/V 键，继续传递
            }
        }

        // 鼠标事件监听器：处理左键点击/拖拽/释放
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self = self else { return event }
            guard let window = self.window, window === event.window else { return event }

            // 使用 hitTest 查找鼠标位置下的实际视图
            // 这在 ZStack 中多终端堆叠时至关重要，确保只有目标终端响应
            let windowLocation = event.locationInWindow
            guard let contentView = window.contentView else { return event }
            let hitView = contentView.hitTest(contentView.convert(windowLocation, from: nil))

            // 仅当本终端视图是实际的点击目标（或包含点击目标）时才处理
            let isTargetView = hitView === self || (hitView?.isDescendant(of: self) ?? false)
            guard isTargetView else { return event }

            let location = self.convert(windowLocation, from: nil)
            // 鼠标按下时记录调试信息
            if event.type == .leftMouseDown {
                self.debugLog("mouseDown inBounds=\(self.bounds.contains(location)) firstResponder=\(String(describing: type(of: window.firstResponder)))")
            }
            // 点击在终端区域内且终端不是第一响应者时，自动聚焦
            if self.bounds.contains(location) && window.firstResponder !== self {
                window.makeFirstResponder(self)
            }
            // 鼠标释放时记录选区状态（异步执行，等待选区更新完成）
            if event.type == .leftMouseUp {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    let selectionText = self.getSelection() ?? ""
                    self.debugLog("mouseUp selectionActive=\(self.selectionActive) selectionLength=\(selectionText.count)")
                    self.debugSelectionSnapshot("mouseUp")
                }
            }
            return event
        }
    }

    /// 移除全局键盘和鼠标事件监听器
    ///
    /// 清理 `installEventMonitors()` 注册的事件监听器，防止内存泄漏。
    /// 在视图从窗口移除或 deinit 时调用。
    func removeEventMonitors() {
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
            keyDownMonitor = nil
        }
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        debugLog("removeEventMonitors")
    }

    /// 析构函数，确保事件监听器被清理
    deinit {
        removeEventMonitors()
    }

    // MARK: - 系统复制/粘贴动作重写

    /// 重写系统复制动作（Edit > Copy 菜单项）
    ///
    /// 使用增强的选区提取逻辑（含回退策略），
    /// 将选区文本写入系统剪贴板。
    ///
    /// - Parameter sender: 动作发送者
    override func copy(_ sender: Any) {
        let selectedText = selectionTextForCopy() ?? ""
        debugLog("copy action selectionActive=\(selectionActive) selectionLength=\(selectedText.count)")
        debugSelectionSnapshot("copy")
        guard !selectedText.isEmpty else {
            debugLog("copy skipped, empty selection")
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(selectedText, forType: .string)
        debugLog("copy wrote clipboard length=\(selectedText.count)")
    }

    /// 重写系统粘贴动作（Edit > Paste 菜单项）
    ///
    /// 从系统剪贴板读取文本，通过 `insertText` 发送到终端。
    /// 文本将通过 SSHSession → PTYController 传递到远程 SSH 进程。
    ///
    /// - Parameter sender: 动作发送者
    override func paste(_ sender: Any) {
        let pasteboard = NSPasteboard.general
        let text = pasteboard.string(forType: .string) ?? ""
        debugLog("paste action clipboardLength=\(text.count)")
        guard !text.isEmpty else {
            debugLog("paste skipped, empty clipboard")
            return
        }
        // 通过 insertText 将文本发送到终端（最终传递到 SSH 进程）
        insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }
}

// MARK: - SwiftUI 终端视图桥接

/// SwiftUI 终端视图包装器
///
/// 通过 `NSViewRepresentable` 协议将 AppKit 的 `TerminalView`（SwiftTerm）
/// 桥接到 SwiftUI 视图树中。负责：
/// - 创建和配置终端视图（主题、字体、事件监听器）
/// - 连接 SSH 会话的输入/输出数据流
/// - 响应主题、字体和焦点状态变化
/// - 管理 Coordinator 协调器处理终端代理回调
///
/// 数据流：
/// ```
/// 用户键盘输入 → TerminalView → Coordinator.send() → SSHSession.write()
/// SSH 输出数据 → SSHSession.onOutput → TerminalView.feed()
/// ```
///
/// - Note: `allowMouseReporting = false` 禁用终端鼠标报告，
///   启用原生文本选择功能（鼠标拖拽选区）。
struct SwiftTermView: NSViewRepresentable {
    /// 关联的 SSH 会话，提供终端 I/O 数据
    let session: SSHSession

    /// 终端主题配色方案（ANSI 颜色、前景/背景色、光标色、选区色）
    var theme: TerminalTheme

    /// 终端字体（影响字符渲染和终端列/行计算）
    var font: NSFont

    /// 是否应将此终端设为焦点（第一响应者），默认为 `true`
    var isFocused: Bool = true

    /// 创建底层 NSView（终端视图）
    ///
    /// 执行以下初始化步骤：
    /// 1. 创建 `KeyTermTerminalView` 实例并安装事件监听器
    /// 2. 应用主题配色（ANSI 颜色、前景/背景色、光标色、选区色）
    /// 3. 禁用鼠标报告以启用原生文本选择
    /// 4. 设置终端代理为 Coordinator
    /// 5. 连接 SSH 会话的输出回调到终端 feed 方法
    ///
    /// - Parameter context: SwiftUI 提供的上下文，包含 Coordinator
    /// - Returns: 配置完成的终端视图
    func makeNSView(context: Context) -> TerminalView {
        // 使用自定义子类（支持增强的复制/粘贴和事件监听）
        let terminalView = KeyTermTerminalView(frame: NSRect.zero)
        terminalView.installEventMonitors()

        // 应用终端主题配色
        terminalView.installColors(theme.ansiColors)      // 16 色 ANSI 调色板
        terminalView.font = font                           // 等宽字体
        terminalView.nativeForegroundColor = theme.foregroundColor  // 默认前景色
        terminalView.nativeBackgroundColor = theme.backgroundColor  // 默认背景色
        terminalView.caretColor = theme.cursorColor                 // 光标颜色
        terminalView.selectedTextBackgroundColor = theme.selectionColor // 选区背景色

        // 记录已应用的主题和字体，用于 updateNSView 中的变更检测
        context.coordinator.lastAppliedThemeId = theme.id
        context.coordinator.lastAppliedFontSize = font.pointSize

        // 禁用终端鼠标报告，启用原生文本选择（鼠标拖拽选区）
        terminalView.allowMouseReporting = false

        // 设置终端代理，处理输入/输出/尺寸变化等回调
        terminalView.terminalDelegate = context.coordinator

        // 在 Coordinator 中保存引用，供代理方法使用
        context.coordinator.terminalView = terminalView
        context.coordinator.session = session

        // 延迟到下一个主线程循环将终端设为第一响应者
        DispatchQueue.main.async { [weak terminalView] in
            terminalView?.window?.makeFirstResponder(terminalView)
        }

        // 连接 SSH 会话输出到终端显示
        // 注意：回调已在 MainActor 上（来自 SSHSession），无需异步跳转
        session.onOutput = { [weak terminalView] data in
            terminalView?.feed(byteArray: ArraySlice(data))
        }

        return terminalView
    }

    /// 更新底层 NSView（响应 SwiftUI 状态变化）
    ///
    /// 当绑定的属性（主题、字体、焦点状态）发生变化时，
    /// SwiftUI 会调用此方法更新终端视图。
    /// 使用 Coordinator 中缓存的上次应用值进行变更检测，避免不必要的更新。
    ///
    /// - Parameter nsView: 需要更新的终端视图
    /// - Parameter context: SwiftUI 提供的上下文
    func updateNSView(_ nsView: TerminalView, context: Context) {
        let coordinator = context.coordinator

        // 检测并更新主题（通过 ID 比较，避免每次都重新应用）
        if coordinator.lastAppliedThemeId != theme.id {
            nsView.installColors(theme.ansiColors)
            nsView.nativeForegroundColor = theme.foregroundColor
            nsView.nativeBackgroundColor = theme.backgroundColor
            nsView.caretColor = theme.cursorColor
            nsView.selectedTextBackgroundColor = theme.selectionColor
            coordinator.lastAppliedThemeId = theme.id
        }

        // 检测并更新字体大小
        if coordinator.lastAppliedFontSize != font.pointSize {
            nsView.font = font
            coordinator.lastAppliedFontSize = font.pointSize
        }

        // 检测并更新焦点状态（将终端设为或取消第一响应者）
        if isFocused != coordinator.lastFocusedState {
            if isFocused {
                DispatchQueue.main.async {
                    nsView.window?.makeFirstResponder(nsView)
                }
            }
            coordinator.lastFocusedState = isFocused
        }
    }

    /// 视图销毁时的清理工作
    ///
    /// 移除事件监听器，防止内存泄漏和悬挂引用。
    ///
    /// - Parameter nsView: 即将销毁的终端视图
    /// - Parameter coordinator: 关联的 Coordinator
    static func dismantleNSView(_ nsView: TerminalView, coordinator: Coordinator) {
        if let terminalView = nsView as? KeyTermTerminalView {
            terminalView.removeEventMonitors()
        }
    }

    /// 创建 Coordinator 协调器
    ///
    /// - Returns: 新的 Coordinator 实例，作为终端视图的代理
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - 终端代理协调器

    /// 终端视图代理协调器
    ///
    /// 实现 `TerminalViewDelegate` 协议，作为 SwiftTerm 终端视图
    /// 与 KeyTerm SSH 会话之间的桥梁。处理以下回调：
    /// - 终端尺寸变化（通知 SSH 进程调整 PTY 窗口大小）
    /// - 用户键盘输入（转发到 SSH 会话写入远程）
    /// - 链接点击（在系统浏览器中打开）
    /// - 剪贴板操作（OSC 52 协议的远程剪贴板写入）
    ///
    /// - Note: 同时缓存上次应用的主题 ID、字体大小和焦点状态，
    ///   供 `updateNSView` 进行变更检测。
    class Coordinator: NSObject, TerminalViewDelegate {
        /// 终端视图弱引用（避免循环引用）
        weak var terminalView: TerminalView?

        /// 关联的 SSH 会话弱引用
        weak var session: SSHSession?

        /// 上次应用的主题 ID，用于变更检测
        var lastAppliedThemeId: String?

        /// 上次应用的字体大小，用于变更检测
        var lastAppliedFontSize: CGFloat?

        /// 上次的焦点状态，用于变更检测
        var lastFocusedState: Bool = false

        /// 终端尺寸变化回调
        ///
        /// 当终端视图的列数或行数变化时（窗口缩放等），
        /// 通知 SSH 会话调整 PTY 窗口大小（通过 TIOCSWINSZ ioctl）。
        ///
        /// - Parameter source: 触发变化的终端视图
        /// - Parameter newCols: 新的列数
        /// - Parameter newRows: 新的行数
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            // 防止无效尺寸（0 或负值会导致 UInt16 转换崩溃）
            guard newCols > 0, newRows > 0 else { return }
            session?.resize(cols: UInt16(newCols), rows: UInt16(newRows))
        }

        /// 终端标题变化回调
        ///
        /// 当远程进程通过转义序列设置终端标题时触发。
        /// 目前未使用，可用于更新会话标签标题。
        ///
        /// - Parameter source: 触发变化的终端视图
        /// - Parameter title: 新的终端标题
        func setTerminalTitle(source: TerminalView, title: String) {
            // 预留：可用于更新会话标签标题
        }

        /// 用户输入数据回调
        ///
        /// 当用户在终端中按键时，SwiftTerm 将按键转换为字节序列后回调此方法。
        /// 将数据转发给 SSH 会话，最终通过 PTY 发送到远程 SSH 进程。
        ///
        /// - Parameter source: 触发输入的终端视图
        /// - Parameter data: 用户输入的字节数据
        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            session?.write(Data(data))
        }

        /// 终端滚动回调
        ///
        /// 当用户滚动终端缓冲区时触发。
        /// 目前未使用。
        ///
        /// - Parameter source: 触发滚动的终端视图
        /// - Parameter position: 当前滚动位置（0.0 ~ 1.0）
        func scrolled(source: TerminalView, position: Double) {
            // 预留：可用于滚动条同步或滚动事件处理
        }

        /// 主机当前目录变化回调
        ///
        /// 当远程 Shell 通过 OSC 7 转义序列报告当前工作目录时触发。
        /// 目前未使用。
        ///
        /// - Parameter source: 触发变化的终端视图
        /// - Parameter directory: 新的工作目录路径，`nil` 表示未知
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
            // 预留：可用于路径显示或文件浏览器同步
        }

        /// 链接点击回调
        ///
        /// 当用户点击终端中检测到的超链接时触发。
        /// 使用系统默认浏览器打开链接。
        ///
        /// - Parameter source: 触发事件的终端视图
        /// - Parameter link: 链接 URL 字符串
        /// - Parameter params: 链接附加参数
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            // 在系统默认浏览器中打开链接
            if let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        }

        /// 剪贴板复制回调（OSC 52 协议）
        ///
        /// 当远程进程通过 OSC 52 转义序列请求将数据写入剪贴板时触发。
        /// 这允许远程 Shell 程序直接操作本地剪贴板。
        ///
        /// - Parameter source: 触发事件的终端视图
        /// - Parameter content: 要复制到剪贴板的数据
        func clipboardCopy(source: TerminalView, content: Data) {
            // 将远程请求的数据写入系统剪贴板
            if let string = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(string, forType: .string)
            }
        }

        /// 可见区域范围变化回调
        ///
        /// 当终端可见区域的行范围发生变化时触发（如滚动、内容更新）。
        /// 目前未使用。
        ///
        /// - Parameter source: 触发变化的终端视图
        /// - Parameter startY: 可见区域起始行
        /// - Parameter endY: 可见区域结束行
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
            // 预留：可用于选区高亮或可见区域追踪
        }
    }
}
