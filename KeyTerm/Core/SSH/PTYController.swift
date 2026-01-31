//
//  PTYController.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/1.
//

import Foundation

/// Controls a pseudo-terminal (PTY) for SSH process interaction
final class PTYController: @unchecked Sendable {
    /// Master file descriptor
    private var masterFD: Int32 = -1

    /// Child process ID
    private var childPID: pid_t = -1

    /// Read dispatch source
    private var readSource: DispatchSourceRead?

    /// Process monitor dispatch source
    private var processSource: DispatchSourceProcess?

    /// Dedicated write queue for async writes (removes main thread blocking)
    private let writeQueue = DispatchQueue(label: "com.keyterm.pty.write", qos: .userInteractive)

    /// Callback for data received from PTY
    var onDataReceived: ((Data) -> Void)?

    /// Callback for process exit
    var onProcessExit: ((Int32) -> Void)?

    /// Current terminal size
    private(set) var terminalSize: (cols: UInt16, rows: UInt16) = (80, 24)

    /// Pending incomplete UTF-8 bytes from previous read
    private var pendingUTF8Bytes = Data()

    /// Whether the PTY is running
    var isRunning: Bool {
        childPID > 0
    }

    deinit {
        stop()
    }

    // MARK: - Public Methods

    /// Start a process with PTY using forkpty
    /// - Parameters:
    ///   - path: Path to the executable
    ///   - arguments: Command arguments
    ///   - environment: Environment variables
    func start(
        path: String,
        arguments: [String],
        environment: [String: String]? = nil
    ) throws {
        // Set up initial window size
        var windowSize = winsize()
        windowSize.ws_col = terminalSize.cols
        windowSize.ws_row = terminalSize.rows
        windowSize.ws_xpixel = 0
        windowSize.ws_ypixel = 0

        // Fork with PTY
        var masterFD: Int32 = -1
        let pid = forkpty(&masterFD, nil, nil, &windowSize)

        if pid < 0 {
            throw PTYError.forkFailed
        } else if pid == 0 {
            // Child process
            executeInChild(path: path, arguments: arguments, environment: environment)
            // If exec fails, exit
            _exit(1)
        } else {
            // Parent process
            self.masterFD = masterFD
            self.childPID = pid

            // Set non-blocking mode
            let flags = fcntl(masterFD, F_GETFL)
            _ = fcntl(masterFD, F_SETFL, flags | O_NONBLOCK)

            // Start reading from master
            startReading()

            // Monitor child process
            startProcessMonitor()
        }
    }

    /// Write data to the PTY asynchronously on a dedicated queue
    /// This removes the main thread blocking from system calls
    func write(_ data: Data) {
        guard masterFD >= 0 else { return }
        let fd = masterFD

        writeQueue.async {
            data.withUnsafeBytes { buffer in
                guard let baseAddress = buffer.baseAddress else { return }
                var remaining = buffer.count
                var offset = 0

                while remaining > 0 {
                    let written = Darwin.write(fd, baseAddress.advanced(by: offset), remaining)
                    if written < 0 {
                        if errno == EAGAIN || errno == EWOULDBLOCK {
                            // Briefly yield and retry for non-blocking FD
                            usleep(100)
                            continue
                        }
                        // Actual error, stop writing
                        break
                    }
                    offset += written
                    remaining -= written
                }
            }
        }
    }

    /// Write string to the PTY
    func write(_ string: String) {
        if let data = string.data(using: .utf8) {
            write(data)
        }
    }

    /// Set terminal size
    func setTerminalSize(cols: UInt16, rows: UInt16) {
        terminalSize = (cols, rows)
        guard masterFD >= 0 else { return }

        var size = winsize()
        size.ws_col = cols
        size.ws_row = rows
        size.ws_xpixel = 0
        size.ws_ypixel = 0

        _ = ioctl(masterFD, TIOCSWINSZ, &size)
    }

    /// Stop the PTY and process
    func stop() {
        // Stop reading
        readSource?.cancel()
        readSource = nil

        // Stop process monitor
        processSource?.cancel()
        processSource = nil

        // Terminate child process
        if childPID > 0 {
            kill(childPID, SIGHUP)
            var status: Int32 = 0
            waitpid(childPID, &status, WNOHANG)
            childPID = -1
        }

        // Close file descriptors
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }
    }

    // MARK: - Private Methods

    private func executeInChild(
        path: String,
        arguments: [String],
        environment: [String: String]?
    ) {
        // Build environment
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        // Set UTF-8 locale with proper CJK support
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        env["LC_CTYPE"] = "en_US.UTF-8"
        // Enable proper handling of East Asian Ambiguous characters as wide
        env["NCURSES_NO_UTF8_ACS"] = "1"
        if let customEnv = environment {
            for (key, value) in customEnv {
                env[key] = value
            }
        }

        // Convert to C strings
        let cPath = strdup(path)
        defer { free(cPath) }

        // Build argv
        var argv: [UnsafeMutablePointer<CChar>?] = []
        argv.append(strdup(path))
        for arg in arguments {
            argv.append(strdup(arg))
        }
        argv.append(nil)
        defer {
            for ptr in argv {
                free(ptr)
            }
        }

        // Build envp
        var envp: [UnsafeMutablePointer<CChar>?] = []
        for (key, value) in env {
            envp.append(strdup("\(key)=\(value)"))
        }
        envp.append(nil)
        defer {
            for ptr in envp {
                free(ptr)
            }
        }

        // Execute
        execve(cPath, &argv, &envp)
    }

    private func startReading() {
        guard masterFD >= 0 else { return }

        let source = DispatchSource.makeReadSource(
            fileDescriptor: masterFD,
            queue: DispatchQueue.global(qos: .userInteractive)
        )

        source.setEventHandler { [weak self] in
            self?.readAvailableData()
        }

        source.setCancelHandler { [weak self] in
            if let fd = self?.masterFD, fd >= 0 {
                close(fd)
                self?.masterFD = -1
            }
        }

        source.resume()
        readSource = source
    }

    private func startProcessMonitor() {
        guard childPID > 0 else { return }

        let source = DispatchSource.makeProcessSource(
            identifier: childPID,
            eventMask: .exit,
            queue: DispatchQueue.global(qos: .userInteractive)
        )

        source.setEventHandler { [weak self] in
            guard let self = self else { return }

            var status: Int32 = 0
            waitpid(self.childPID, &status, 0)

            // Extract exit code (reimplementing C macros in Swift)
            let exitCode: Int32
            let wstatus = status & 0x7F
            if wstatus == 0 {
                // WIFEXITED: normal exit
                exitCode = (status >> 8) & 0xFF
            } else if wstatus != 0x7F {
                // WIFSIGNALED: terminated by signal
                exitCode = -wstatus
            } else {
                exitCode = -1
            }

            DispatchQueue.main.async {
                self.onProcessExit?(exitCode)
            }
        }

        source.resume()
        processSource = source
    }

    private func readAvailableData() {
        guard masterFD >= 0 else { return }

        var buffer = [UInt8](repeating: 0, count: 8192)
        let bytesRead = read(masterFD, &buffer, buffer.count)

        if bytesRead > 0 {
            // Combine with pending incomplete UTF-8 bytes
            var data = pendingUTF8Bytes
            data.append(contentsOf: buffer[0..<bytesRead])
            pendingUTF8Bytes = Data()

            // Split at UTF-8 boundary to avoid breaking multi-byte characters
            let (completeData, incompleteBytes) = splitUTF8Boundary(data)
            pendingUTF8Bytes = incompleteBytes

            if !completeData.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onDataReceived?(completeData)
                }
            }
        } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
            // Read error (not just would-block), stop reading
            readSource?.cancel()
        }
    }

    // MARK: - UTF-8 Boundary Handling

    /// Split data at a valid UTF-8 boundary to prevent breaking multi-byte characters
    /// Returns (complete UTF-8 data, incomplete trailing bytes)
    private func splitUTF8Boundary(_ data: Data) -> (Data, Data) {
        guard !data.isEmpty else { return (Data(), Data()) }

        let bytes = Array(data)
        var splitIndex = bytes.count

        // Scan backwards to find incomplete UTF-8 sequence at the end
        // UTF-8 encoding:
        // - 0xxxxxxx: single byte (ASCII)
        // - 110xxxxx 10xxxxxx: 2 bytes
        // - 1110xxxx 10xxxxxx 10xxxxxx: 3 bytes (Chinese characters)
        // - 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx: 4 bytes
        // - 10xxxxxx: continuation byte

        var i = bytes.count - 1
        var continuationCount = 0

        // Count trailing continuation bytes (10xxxxxx)
        while i >= 0 && (bytes[i] & 0xC0) == 0x80 {
            continuationCount += 1
            i -= 1
        }

        if i >= 0 {
            let leadByte = bytes[i]

            // Determine expected sequence length from lead byte
            let expectedLength: Int
            if (leadByte & 0x80) == 0x00 {
                // ASCII - single byte, complete
                expectedLength = 1
            } else if (leadByte & 0xE0) == 0xC0 {
                // 2-byte sequence
                expectedLength = 2
            } else if (leadByte & 0xF0) == 0xE0 {
                // 3-byte sequence (common for Chinese/Japanese/Korean)
                expectedLength = 3
            } else if (leadByte & 0xF8) == 0xF0 {
                // 4-byte sequence (emoji, rare CJK)
                expectedLength = 4
            } else {
                // Invalid lead byte, treat as complete
                expectedLength = 1
            }

            let actualLength = continuationCount + 1

            if actualLength < expectedLength {
                // Incomplete sequence - split before the lead byte
                splitIndex = i
            }
        }

        if splitIndex == bytes.count {
            return (data, Data())
        } else if splitIndex == 0 {
            return (Data(), data)
        } else {
            return (Data(bytes[0..<splitIndex]), Data(bytes[splitIndex...]))
        }
    }
}

// MARK: - Errors
enum PTYError: Error, LocalizedError {
    case forkFailed
    case execFailed

    var errorDescription: String? {
        switch self {
        case .forkFailed:
            return "Failed to fork process with PTY"
        case .execFailed:
            return "Failed to execute command"
        }
    }
}
