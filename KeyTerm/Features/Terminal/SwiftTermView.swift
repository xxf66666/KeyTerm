//
//  SwiftTermView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI
import SwiftTerm

class KeyTermTerminalView: TerminalView {

    private var keyDownMonitor: Any?
    private var mouseMonitor: Any?

    fileprivate func debugLog(_ message: String) {
        #if DEBUG
        print("[KeyTerm][TerminalDebug] \(message)")
        #endif
    }

    private func debugSelectionSnapshot(_ context: String) {
        #if DEBUG
        let selectionInfo = selectionDebugInfo()
        let range = selectedRange()
        let rangeText = (range.location == NSNotFound || range.length == 0) ? "empty" : "loc=\(range.location) len=\(range.length)"
        let bufferInfo = "cols=\(terminal.cols) rows=\(terminal.rows) yDisp=\(terminal.buffer.yDisp)"
        debugLog("\(context) selectionInfo=\(selectionInfo) selectedRange=\(rangeText) \(bufferInfo)")
        #endif
    }

    private func selectionDebugInfo() -> [String: String] {
        var mirror: Mirror? = Mirror(reflecting: self)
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

    private func selectionFields(from selection: Any) -> [String: String] {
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

    private func isFirstResponderWithinTerminal() -> Bool {
        guard let window = window, let responderView = window.firstResponder as? NSView else { return false }
        if responderView === self {
            return true
        }
        if responderView.isDescendant(of: self) {
            return true
        }
        return self.isDescendant(of: responderView)
    }

    private func copySelectionToPasteboard() -> Int? {
        guard let selectedText = selectionTextForCopy(), !selectedText.isEmpty else { return nil }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(selectedText, forType: .string)
        return selectedText.count
    }

    private func selectionTextForCopy() -> String? {
        if let selectedText = getSelection(), !selectedText.isEmpty {
            return selectedText
        }
        let range = selectedRange()
        if let fallback = fallbackSelectionText(for: range, stride: terminal.rows) {
            debugLog("fallback selection using stride=rows length=\(fallback.count)")
            return fallback
        }
        if let fallback = fallbackSelectionText(for: range, stride: terminal.cols) {
            debugLog("fallback selection using stride=cols length=\(fallback.count)")
            return fallback
        }
        return nil
    }

    private func fallbackSelectionText(for range: NSRange, stride: Int) -> String? {
        guard range.location != NSNotFound, range.length > 0 else { return nil }
        guard stride > 0 else { return nil }
        let bufferData = terminal.getBufferAsData(kind: .active, encoding: .utf8)
        guard let bufferText = String(data: bufferData, encoding: .utf8) else { return nil }
        var lines = bufferText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if lines.last == "" {
            lines.removeLast()
        }

        let start = positionFromRangeLocation(range.location, stride: stride)
        let end = positionFromRangeLocation(range.location + range.length, stride: stride)
        guard start.row >= 0, end.row >= 0 else { return nil }
        guard start.row < lines.count, end.row < lines.count else { return nil }

        func sliceLine(_ line: String, startCol: Int, endCol: Int) -> String {
            let clampedStart = max(0, min(startCol, line.count))
            let clampedEnd = max(clampedStart, min(endCol, line.count))
            let startIndex = line.index(line.startIndex, offsetBy: clampedStart)
            let endIndex = line.index(line.startIndex, offsetBy: clampedEnd)
            return String(line[startIndex..<endIndex])
        }

        if start.row == end.row {
            return sliceLine(lines[start.row], startCol: start.col, endCol: end.col)
        }

        var parts: [String] = []
        parts.append(sliceLine(lines[start.row], startCol: start.col, endCol: lines[start.row].count))
        if end.row > start.row + 1 {
            parts.append(contentsOf: lines[(start.row + 1)..<end.row])
        }
        parts.append(sliceLine(lines[end.row], startCol: 0, endCol: end.col))
        return parts.joined(separator: "\n")
    }

    private func positionFromRangeLocation(_ location: Int, stride: Int) -> Position {
        let row = location / stride
        let col = location % stride
        return Position(col: col, row: row)
    }

    func installEventMonitors() {
        guard keyDownMonitor == nil else { return }
        debugLog("installEventMonitors")
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            guard let window = self.window, window.isKeyWindow else { return event }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) else {
                return event
            }

            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c":
                let selectionText = self.getSelection() ?? ""
                self.debugLog("Cmd+C keyDown selectionActive=\(self.selectionActive) selectionLength=\(selectionText.count)")
                self.debugSelectionSnapshot("Cmd+C")
                if let copiedLength = self.copySelectionToPasteboard() {
                    self.debugLog("Cmd+C handled, copiedLength=\(copiedLength)")
                    return nil
                }
                self.debugLog("Cmd+C not handled, passing to responder")
                return event
            case "v":
                guard self.isFirstResponderWithinTerminal() else { return event }
                self.debugLog("Cmd+V keyDown firstResponderWithinTerminal=true")
                self.paste(self)
                return nil
            default:
                return event
            }
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self = self else { return event }
            guard let window = self.window, window === event.window else { return event }

            // Use hitTest to find the actual view under the click
            // This is critical when multiple terminals are stacked in ZStack
            let windowLocation = event.locationInWindow
            guard let contentView = window.contentView else { return event }
            let hitView = contentView.hitTest(contentView.convert(windowLocation, from: nil))

            // Only handle if this terminal is the actual target (or contains the target)
            let isTargetView = hitView === self || (hitView?.isDescendant(of: self) ?? false)
            guard isTargetView else { return event }

            let location = self.convert(windowLocation, from: nil)
            if event.type == .leftMouseDown {
                self.debugLog("mouseDown inBounds=\(self.bounds.contains(location)) firstResponder=\(String(describing: type(of: window.firstResponder)))")
            }
            if self.bounds.contains(location) && window.firstResponder !== self {
                window.makeFirstResponder(self)
            }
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

    deinit {
        removeEventMonitors()
    }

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

    override func paste(_ sender: Any) {
        let pasteboard = NSPasteboard.general
        let text = pasteboard.string(forType: .string) ?? ""
        debugLog("paste action clipboardLength=\(text.count)")
        guard !text.isEmpty else {
            debugLog("paste skipped, empty clipboard")
            return
        }
        insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }
}

/// SwiftUI wrapper for SwiftTerm's TerminalView
struct SwiftTermView: NSViewRepresentable {
    /// The SSH session to connect to
    let session: SSHSession

    /// Terminal theme
    var theme: TerminalTheme

    /// Terminal font
    var font: NSFont

    /// Whether this terminal should be the focused (first responder)
    var isFocused: Bool = true

    func makeNSView(context: Context) -> TerminalView {
        // Use our subclass
        let terminalView = KeyTermTerminalView(frame: NSRect.zero)
        terminalView.installEventMonitors()

        // Configure appearance from theme
        terminalView.installColors(theme.ansiColors)
        terminalView.font = font
        terminalView.nativeForegroundColor = theme.foregroundColor
        terminalView.nativeBackgroundColor = theme.backgroundColor
        terminalView.caretColor = theme.cursorColor
        terminalView.selectedTextBackgroundColor = theme.selectionColor

        // Track applied theme
        context.coordinator.lastAppliedThemeId = theme.id
        context.coordinator.lastAppliedFontSize = font.pointSize

        // Enable selection and interaction
        // Set to false to enable native text selection via mouse
        terminalView.allowMouseReporting = false

        // Set delegate
        terminalView.terminalDelegate = context.coordinator

        // Store reference in coordinator
        context.coordinator.terminalView = terminalView
        context.coordinator.session = session

        DispatchQueue.main.async { [weak terminalView] in
            terminalView?.window?.makeFirstResponder(terminalView)
        }

        // Connect session output to terminal
        // Note: Callback is already on MainActor (from SSHSession), no async hop needed
        session.onOutput = { [weak terminalView] data in
            terminalView?.feed(byteArray: ArraySlice(data))
        }

        return terminalView
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {
        let coordinator = context.coordinator

        // Update theme if changed
        if coordinator.lastAppliedThemeId != theme.id {
            nsView.installColors(theme.ansiColors)
            nsView.nativeForegroundColor = theme.foregroundColor
            nsView.nativeBackgroundColor = theme.backgroundColor
            nsView.caretColor = theme.cursorColor
            nsView.selectedTextBackgroundColor = theme.selectionColor
            coordinator.lastAppliedThemeId = theme.id
        }

        // Update font if changed
        if coordinator.lastAppliedFontSize != font.pointSize {
            nsView.font = font
            coordinator.lastAppliedFontSize = font.pointSize
        }

        // Transfer first responder when focus state changes
        if isFocused != coordinator.lastFocusedState {
            if isFocused {
                DispatchQueue.main.async {
                    nsView.window?.makeFirstResponder(nsView)
                }
            }
            coordinator.lastFocusedState = isFocused
        }
    }

    static func dismantleNSView(_ nsView: TerminalView, coordinator: Coordinator) {
        if let terminalView = nsView as? KeyTermTerminalView {
            terminalView.removeEventMonitors()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator: NSObject, TerminalViewDelegate {
        weak var terminalView: TerminalView?
        weak var session: SSHSession?
        var lastAppliedThemeId: String?
        var lastAppliedFontSize: CGFloat?
        var lastFocusedState: Bool = false

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            // Guard against invalid sizes (0 or negative values would crash UInt16 conversion)
            guard newCols > 0, newRows > 0 else { return }
            session?.resize(cols: UInt16(newCols), rows: UInt16(newRows))
        }

        func setTerminalTitle(source: TerminalView, title: String) {
            // Could update session title here
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            session?.write(Data(data))
        }

        func scrolled(source: TerminalView, position: Double) {
            // Handle scroll if needed
        }

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
            // Handle directory change if needed
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            // Open links in browser
            if let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        }

        func clipboardCopy(source: TerminalView, content: Data) {
            // Handle explicit clipboard copy requests from the backend (OSC 52)
            if let string = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(string, forType: .string)
            }
        }

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
            // Handle range change if needed (e.g., for selection)
        }
    }
}
