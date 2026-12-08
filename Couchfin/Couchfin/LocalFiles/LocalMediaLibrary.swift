//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import Logging
import Observation
import UniformTypeIdentifiers

/// A video file on this device that Couchfin can play without a server.
struct LocalMediaFile: Codable, Hashable, Identifiable {

    enum Location: Codable, Hashable {

        /// In Couchfin's Documents folder (Finder file sharing, "On My iPhone › Couchfin", AirDrop inbox).
        case documents(relativePath: String)
        /// Anywhere else (Files app, iCloud Drive). Kept as a bookmark so moves and renames still resolve.
        case bookmark(Data)
    }

    let id: String
    var displayName: String
    var location: Location
    var lastKnownPath: String?
    var fileSize: Int64?
    let addedDate: Date

    var itemID: String {
        CouchfinLocalItem.idPrefix + id
    }
}

/// Watched state and resume point for one local file. Shared by everyone on this device.
struct LocalPlaybackProgress: Codable, Hashable {

    var positionSeconds: Double = 0
    var durationSeconds: Double?
    var isWatched = false
    var lastPlayedDate: Date?

    var fractionWatched: Double? {
        guard let durationSeconds, durationSeconds > 0, positionSeconds > 0 else { return nil }

        return min(1, positionSeconds / durationSeconds)
    }

    var isInProgress: Bool {
        positionSeconds >= 1 && !isWatched
    }

    /// Couchfin rule (no server to decide): watched past 90%, or within the last 2 minutes of anything over 10 minutes.
    static func isPastWatchedThreshold(position: Double, duration: Double?) -> Bool {
        guard let duration, duration > 0 else { return false }

        if position >= duration * 0.9 {
            return true
        }
        return duration > 600 && duration - position <= 120
    }
}

@MainActor
@Observable
final class LocalMediaLibrary {

    static let shared = LocalMediaLibrary()

    static let videoExtensions: Set<String> = [
        "mkv",
        "mka",
        "mk3d",
        "webm",
        "mp4",
        "m4v",
        "mov",
        "avi",
        "wmv",
        "flv",
        "ts",
        "m2ts",
        "mts",
        "mpg",
        "mpeg",
        "vob",
        "3gp",
        "3g2",
        "ogv",
        "divx",
        "rmvb",
    ]

    static var importableTypes: [UTType] {
        [.movie, .audiovisualContent, .video] + ["mkv", "webm", "avi", "wmv", "flv", "ts", "m2ts"]
            .compactMap { UTType(filenameExtension: $0) }
    }

    private(set) var files: [LocalMediaFile] = []
    private(set) var progress: [String: LocalPlaybackProgress] = [:]

    /// Set when a file arrives via "Open in Couchfin". The On This Device screen plays it and clears it.
    var pendingPlaybackFileID: String?

    @ObservationIgnored
    private var accessedURLs: [String: URL] = [:]
    @ObservationIgnored
    private let logger = Logger.couchfin()

    private struct Snapshot: Codable {

        var files: [LocalMediaFile]
        var progress: [String: LocalPlaybackProgress]
    }

    private init() {
        load()
        scanDocuments()
    }

    // MARK: - Sorted views

    var continueWatching: [LocalMediaFile] {
        files
            .filter { progress[$0.id]?.isInProgress == true }
            .sorted { (progress[$0.id]?.lastPlayedDate ?? .distantPast) > (progress[$1.id]?.lastPlayedDate ?? .distantPast) }
    }

    var allFiles: [LocalMediaFile] {
        files.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    func file(id: String) -> LocalMediaFile? {
        files.first { $0.id == id }
    }

    // MARK: - Adding files

    /// Adds files picked in the Files app or opened from another app. Returns the added (or existing) file IDs.
    @discardableResult
    func add(urls: [URL]) -> [String] {
        var ids: [String] = []

        for url in urls where Self.videoExtensions.contains(url.pathExtension.lowercased()) {
            let path = url.standardizedFileURL.path

            if let relative = documentsRelativePath(for: url) {
                scanDocuments()
                if let existing = files.first(where: { $0.location == .documents(relativePath: relative) }) {
                    ids.append(existing.id)
                }
                continue
            }

            if let existing = files.first(where: { $0.lastKnownPath == path }) {
                ids.append(existing.id)
                continue
            }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let bookmark = try url.bookmarkData()
                let file = LocalMediaFile(
                    id: UUID().uuidString,
                    displayName: url.deletingPathExtension().lastPathComponent,
                    location: .bookmark(bookmark),
                    lastKnownPath: path,
                    fileSize: Self.fileSize(of: url),
                    addedDate: .now
                )
                files.append(file)
                ids.append(file.id)
            } catch {
                logger.error("Unable to bookmark local file: \(error.localizedDescription)")
            }
        }

        save()
        return ids
    }

    /// Lists videos in the app's Documents folder (Finder file sharing and AirDrop land here).
    func scanDocuments() {
        guard let documents = Self.documentsDirectory,
              let enumerator = FileManager.default.enumerator(
                  at: documents,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles]
              )
        else { return }

        var found: Set<String> = []

        for case let url as URL in enumerator where Self.videoExtensions.contains(url.pathExtension.lowercased()) {
            guard let relative = documentsRelativePath(for: url) else { continue }

            found.insert(relative)

            guard !files.contains(where: { $0.location == .documents(relativePath: relative) }) else { continue }

            files.append(LocalMediaFile(
                id: "doc-" + relative,
                displayName: url.deletingPathExtension().lastPathComponent,
                location: .documents(relativePath: relative),
                lastKnownPath: url.standardizedFileURL.path,
                fileSize: Self.fileSize(of: url),
                addedDate: .now
            ))
        }

        // Files removed from the Documents folder outside the app.
        files.removeAll { file in
            if case let .documents(relative) = file.location {
                return !found.contains(relative)
            }
            return false
        }

        save()
    }

    // MARK: - Removing files

    /// Files in Couchfin's own folder are deleted from the device. Others are only removed from the list.
    func remove(_ file: LocalMediaFile) {
        if case let .documents(relative) = file.location, let documents = Self.documentsDirectory {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(relative))
        }

        endAccess(fileID: file.id)
        files.removeAll { $0.id == file.id }
        progress[file.id] = nil
        save()
    }

    func isStoredInApp(_ file: LocalMediaFile) -> Bool {
        if case .documents = file.location {
            return true
        }
        return false
    }

    // MARK: - File access

    /// Resolves the file and keeps security-scoped access open until `endAccess`.
    func beginAccess(_ file: LocalMediaFile) throws -> URL {
        if let url = accessedURLs[file.id] {
            return url
        }

        switch file.location {
        case let .documents(relative):
            guard let documents = Self.documentsDirectory else { throw CocoaError(.fileNoSuchFile) }

            let url = documents.appendingPathComponent(relative)
            guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }

            return url

        case let .bookmark(data):
            var isStale = false
            let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }

            accessedURLs[file.id] = url

            if let index = files.firstIndex(where: { $0.id == file.id }) {
                if isStale, let refreshed = try? url.bookmarkData() {
                    files[index].location = .bookmark(refreshed)
                }
                files[index].lastKnownPath = url.standardizedFileURL.path
                files[index].displayName = url.deletingPathExtension().lastPathComponent
                save()
            }

            return url
        }
    }

    /// Closes security-scoped access. mpv keeps its already-open file handle, and `beginAccess` reopens on demand
    /// (track changes rebuild the item through the resolver).
    func endAccess(fileID: String) {
        accessedURLs.removeValue(forKey: fileID)?.stopAccessingSecurityScopedResource()
    }

    /// True while an On This Device screen is on screen, so "Open in" does not push another one.
    var isScreenVisible = false

    // MARK: - Progress

    func recordProgress(fileID: String, position: Double, duration: Double?) {
        var record = progress[fileID] ?? LocalPlaybackProgress()

        if let duration, duration > 0 {
            record.durationSeconds = duration
        }

        if LocalPlaybackProgress.isPastWatchedThreshold(position: position, duration: record.durationSeconds) {
            record.isWatched = true
            record.positionSeconds = 0
        } else {
            record.positionSeconds = max(0, position)
        }

        record.lastPlayedDate = .now
        progress[fileID] = record
        save()
    }

    func setWatched(_ isWatched: Bool, fileID: String) {
        var record = progress[fileID] ?? LocalPlaybackProgress()
        record.isWatched = isWatched
        record.positionSeconds = 0
        progress[fileID] = record
        save()
    }

    // MARK: - Opening from other apps

    /// The list screen can sit under the full-screen player, so a file opened during playback is handled here.
    func open(url: URL) {
        guard let id = add(urls: [url]).first, let file = file(id: id) else { return }

        let manager = Container.shared.mediaPlayerManager()

        if let current = manager.currentSession, current.hasActivePlayback {
            if current.item.isCouchfinLocalFile {
                // Swap the file in the open player.
                try? LocalFilePlayback.play(file) { _ in }
                return
            }

            // A server video is playing: close it, then On This Device starts the file.
            manager.stop()
        }

        pendingPlaybackFileID = id
    }

    // MARK: - Files app folder

    /// The Files app hides an app's folder under On My iPhone while its Documents folder is empty.
    /// Keep a short note there so "Couchfin" is always visible as a place to drop videos.
    nonisolated static func prepareDocumentsFolder() {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return }

        let visibleItems = (try? manager.contentsOfDirectory(
            at: documents,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        guard visibleItems.isEmpty else { return }

        let note = """
        Put videos in this folder (or any folder inside it) and they appear in Couchfin under On This Device.
        You can also copy videos here from a Mac in Finder: select your iPhone, then Files, then Couchfin.
        """
        try? Data(note.utf8).write(to: documents.appendingPathComponent("Put videos here.txt"), options: .atomic)
    }

    // MARK: - Persistence

    private static var documentsDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    private static var storeURL: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("Couchfin/LocalFiles", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    private func documentsRelativePath(for url: URL) -> String? {
        guard let documents = Self.documentsDirectory?.standardizedFileURL.resolvingSymlinksInPath().path else { return nil }

        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        guard path.hasPrefix(documents + "/") else { return nil }

        return String(path.dropFirst(documents.count + 1))
    }

    private static func fileSize(of url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    private func load() {
        guard let url = Self.storeURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }

        files = snapshot.files
        progress = snapshot.progress
    }

    private func save() {
        guard let url = Self.storeURL else { return }

        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Snapshot(files: files, progress: progress))
            try data.write(to: url, options: .atomic)
        } catch {
            logger.error("Unable to save local library: \(error.localizedDescription)")
        }
    }
}
