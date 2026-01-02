//
//  SwiftTermView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import SwiftUI
import SwiftTerm

/// SwiftUI wrapper for SwiftTerm's TerminalView
struct SwiftTermView: NSViewRepresentable {
    /// The SSH session to connect to
    let session: SSHSession

    /// Terminal font
    var font: NSFont = .monospacedSystemFont(ofSize: 14, weight: .regular)

    /// Terminal colors
    var foregroundColor: NSColor = .white
    var backgroundColor: NSColor = .black

    func makeNSView(context: Context) -> TerminalView {
        let terminalView = TerminalView(frame: .zero)

        // Configure appearance
        terminalView.configureNativeColors()
        terminalView.font = font
        terminalView.nativeForegroundColor = foregroundColor
        terminalView.nativeBackgroundColor = backgroundColor
        
        // Enable selection and interaction
        terminalView.allowMouseReporting = false  // Disable mouse reporting to enable native selection
        
        // Set delegate
        terminalView.terminalDelegate = context.coordinator

        // Store reference in coordinator
        context.coordinator.terminalView = terminalView
        context.coordinator.session = session

        // Connect session output to terminal
        session.onOutput = { data in
            Task { @MainActor in
                terminalView.feed(byteArray: ArraySlice(data))
            }
        }

        // Connect session and start
        session.connect()

        return terminalView
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {
        // Update font if changed
        if nsView.font != font {
            nsView.font = font
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator: NSObject, TerminalViewDelegate {
        weak var terminalView: TerminalView?
        weak var session: SSHSession?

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
            // Copy content to clipboard
            if let string = String(data: content, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(string, forType: .string)
            }
        }

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
            // Handle range change if needed (e.g., for selection)
        }
        
        func pasteEvent(source: TerminalView, content: Data) {
            // Handle paste from clipboard
            session?.write(content)
        }
    }
}
