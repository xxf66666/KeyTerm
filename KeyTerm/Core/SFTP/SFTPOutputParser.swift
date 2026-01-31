//
//  SFTPOutputParser.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

import Foundation

/// Parses sftp command output into structured data
struct SFTPOutputParser {

    // MARK: - Prompt Detection

    /// Check if the output contains the sftp> prompt (check last non-empty line)
    static func isPrompt(_ text: String) -> Bool {
        let lines = text.components(separatedBy: .newlines)
        guard let lastLine = lines.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return false
        }
        return lastLine.trimmingCharacters(in: .whitespaces) == "sftp>"
    }

    // MARK: - Directory Listing

    /// Parse `ls -la` output into file entries
    static func parseDirectoryListing(_ output: String) -> [SFTPFileEntry] {
        var entries: [SFTPFileEntry] = []
        let lines = output.components(separatedBy: .newlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  !trimmed.hasPrefix("sftp>"),
                  !trimmed.hasPrefix("total ") else { continue }

            if let entry = parseLsLine(trimmed) {
                // Skip . and ..
                if entry.name == "." || entry.name == ".." { continue }
                entries.append(entry)
            }
        }

        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Parse a single ls -la line
    /// Format: -rw-r--r--    1 user     group        1234 Jan 30 12:00 filename
    private static func parseLsLine(_ line: String) -> SFTPFileEntry? {
        // Split by whitespace, but preserve filename (which may contain spaces)
        let components = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
        guard components.count >= 9 else { return nil }

        let permissions = String(components[0])
        let owner = String(components[2])
        let group = String(components[3])
        let size = Int64(components[4]) ?? 0
        let dateStr = "\(components[5]) \(components[6]) \(components[7])"
        var name = String(components[8])

        // Strip path prefix — some sftp implementations include full path
        if name.contains("/") {
            name = (name as NSString).lastPathComponent
        }

        let isDirectory = permissions.hasPrefix("d")

        return SFTPFileEntry(
            name: name,
            isDirectory: isDirectory,
            size: size,
            permissions: permissions,
            modifiedDate: dateStr,
            owner: owner,
            group: group
        )
    }

    // MARK: - PWD

    /// Parse pwd output: 'Remote working directory: /path/to/dir'
    static func parsePwd(_ output: String) -> String? {
        let lines = output.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Remote working directory:") {
                return trimmed
                    .replacingOccurrences(of: "Remote working directory:", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            // Sometimes pwd just returns the path directly
            if trimmed.hasPrefix("/") && !trimmed.contains(" ") {
                return trimmed
            }
        }
        return nil
    }

    // MARK: - Transfer Progress

    /// Parse transfer progress line
    /// Format: 'Fetching /remote/file to local/file' or 'filename   100%  123KB  1.2MB/s  00:00'
    static func parseTransferProgress(_ text: String) -> TransferProgress? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)

        // Match: filename   100%  123KB  1.2MB/s  00:00
        // or: filename   50%  62KB  512KB/s  00:01
        let pattern = #"(\S+)\s+(\d+)%\s+(\S+)\s+(\S+)\s+(\S+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else {
            return nil
        }

        let groups = (0..<match.numberOfRanges).compactMap { i -> String? in
            guard let range = Range(match.range(at: i), in: trimmed) else { return nil }
            return String(trimmed[range])
        }

        guard groups.count >= 4 else { return nil }

        return TransferProgress(
            percent: Int(groups[2]) ?? 0,
            transferred: groups[3],
            speed: groups.count >= 5 ? groups[4] : "",
            eta: groups.count >= 6 ? groups[5] : ""
        )
    }

    struct TransferProgress {
        let percent: Int
        let transferred: String
        let speed: String
        let eta: String
    }

    // MARK: - Error Detection

    /// Detect errors in sftp output
    static func detectError(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let errorPrefixes = [
            "Couldn't",
            "No such file",
            "Permission denied",
            "Failure",
            "Connection closed",
            "Connection reset",
            "Network is unreachable",
        ]
        for prefix in errorPrefixes {
            if trimmed.contains(prefix) {
                return trimmed
            }
        }
        return nil
    }
}
