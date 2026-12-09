//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

public enum DownloadStoreError: Error, Equatable {

    case corruptManifest(URL)
    /// A server, user or item ID that is not a plain identifier (it could escape the downloads folder).
    case unsafePathComponent(String)
}

/// IDs and file extensions come from the server, so they are checked before they become paths.
public enum DownloadPathSafety {

    /// Letters, digits and dashes only, 1 to 64 characters (Jellyfin IDs are 32 hex digits).
    public static func isSafeComponent(_ component: String) -> Bool {
        (1 ... 64).contains(component.count) && component.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// A lowercase extension of 1 to 8 letters or digits, or `fallback`.
    public static func safeFileExtension(_ candidate: String?, fallback: String) -> String {
        let value = (candidate ?? "").lowercased()
        let isSafe = (1 ... 8).contains(value.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return isSafe ? value : fallback
    }

    static func check(_ components: String...) throws {
        for component in components where !isSafeComponent(component) {
            throw DownloadStoreError.unsafePathComponent(component)
        }
    }
}

public extension DownloadKey {

    /// Whether every ID is a plain identifier that is safe to use as a folder name.
    var isSafeForPaths: Bool {
        DownloadPathSafety.isSafeComponent(serverID) && DownloadPathSafety.isSafeComponent(userID)
            && DownloadPathSafety.isSafeComponent(itemID)
    }
}

/// Reads and writes download manifests and media folders under a root directory.
public actor DownloadStore {

    public nonisolated let rootURL: URL

    private struct Manifest: Codable {

        var version: Int
        var records: [DownloadRecord]
    }

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    private func userURL(_ serverID: String, _ userID: String) -> URL {
        rootURL.appendingPathComponent(serverID, isDirectory: true)
            .appendingPathComponent(userID, isDirectory: true)
    }

    private func manifestURL(_ serverID: String, _ userID: String) -> URL {
        userURL(serverID, userID).appendingPathComponent("manifest.json")
    }

    private func ensureRoot() throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: rootURL.path) else { return }

        try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        var url = rootURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    /// Loads records; a missing manifest gives `[]`, a corrupt one throws and is left in place.
    public func load(serverID: String, userID: String) throws -> [DownloadRecord] {
        try DownloadPathSafety.check(serverID, userID)
        let url = manifestURL(serverID, userID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }

        let data = try Data(contentsOf: url)
        do {
            return try decoder().decode(Manifest.self, from: data).records
        } catch {
            throw DownloadStoreError.corruptManifest(url)
        }
    }

    /// Atomically writes the manifest.
    public func save(_ records: [DownloadRecord], serverID: String, userID: String) throws {
        try DownloadPathSafety.check(serverID, userID)
        try ensureRoot()
        let dir = userURL(serverID, userID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder().encode(Manifest(version: 1, records: records))
        try data.write(to: manifestURL(serverID, userID), options: .atomic)
    }

    /// The item's media folder, created if needed.
    public func itemDirectory(for key: DownloadKey) throws -> URL {
        try DownloadPathSafety.check(key.serverID, key.userID, key.itemID)
        try ensureRoot()
        let url = userURL(key.serverID, key.userID).appendingPathComponent(key.itemID, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Deletes the item's media folder, if present.
    public func deleteItemFiles(for key: DownloadKey) throws {
        try DownloadPathSafety.check(key.serverID, key.userID, key.itemID)
        let url = userURL(key.serverID, key.userID).appendingPathComponent(key.itemID, isDirectory: true)
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        try FileManager.default.removeItem(at: url)
    }

    /// Every server/user folder that exists under the root.
    public func allUserFolders() -> [(serverID: String, userID: String)] {
        let fm = FileManager.default
        func subdirs(_ url: URL) -> [String] {
            let items = (try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey]
            )) ?? []
            return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map(\.lastPathComponent)
                .sorted()
        }
        var result: [(serverID: String, userID: String)] = []
        for server in subdirs(rootURL) {
            for user in subdirs(rootURL.appendingPathComponent(server, isDirectory: true))
                where DownloadPathSafety.isSafeComponent(server) && DownloadPathSafety.isSafeComponent(user) {
                result.append((server, user))
            }
        }
        return result
    }

    /// Total size in bytes of all files under the user's folder.
    public func usedBytes(serverID: String, userID: String) -> Int64 {
        guard (try? DownloadPathSafety.check(serverID, userID)) != nil else { return 0 }

        let url = userURL(serverID, userID)
        guard let e = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }

        var total: Int64 = 0
        for case let file as URL in e {
            let v = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true {
                total += Int64(v?.fileSize ?? 0)
            }
        }
        return total
    }
}
