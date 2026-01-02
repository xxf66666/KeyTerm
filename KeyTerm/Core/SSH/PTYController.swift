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

    /// Callback for data received from PTY
    var onDataReceived: ((Data) -> Void)?

    /// Callback for process exit
    var onProcessExit: ((Int32) -> Void)?

    /// Current terminal size
    private var terminalSize: (cols: UInt16, rows: UInt16) = (80, 24)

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

    /// Write data to the PTY
    func write(_ data: Data) {
        guard masterFD >= 0 else { return }

        data.withUnsafeBytes { buffer in
            if let baseAddress = buffer.baseAddress {
                _ = Darwin.write(masterFD, baseAddress, buffer.count)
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
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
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
            let data = Data(bytes: buffer, count: bytesRead)
            DispatchQueue.main.async { [weak self] in
                self?.onDataReceived?(data)
            }
        } else if bytesRead < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
            // Read error (not just would-block), stop reading
            readSource?.cancel()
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
