//
//  PrivateKeyStore.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/3.
//

import Foundation

/// Stores private keys inside the app support directory with safe permissions.
final class PrivateKeyStore: Sendable {
    static let shared = PrivateKeyStore()

    private let fileManager = FileManager.default

    private init() {}

    func importKey(from sourceURL: URL, identityId: UUID, displayName: String?) throws -> URL {
        let targetDirectory = try ensureDirectory()
        let safeName = sanitizedFileName(displayName ?? sourceURL.lastPathComponent)
        let fileName = "\(identityId.uuidString)-\(safeName)"
        let destinationURL = targetDirectory.appendingPathComponent(fileName)

        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destinationURL.path)

        return destinationURL
    }

    private func ensureDirectory() throws -> URL {
        let appSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        let appFolder = appSupport.appendingPathComponent("KeyTerm", isDirectory: true)
        let keyFolder = appFolder.appendingPathComponent("Keys", isDirectory: true)

        if !fileManager.fileExists(atPath: keyFolder.path) {
            try fileManager.createDirectory(
                at: keyFolder,
                withIntermediateDirectories: true
            )
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: keyFolder.path)
        }

        return keyFolder
    }

    private func sanitizedFileName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "private_key" : trimmed
    }
}
