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
        /// Inside a folder the person added (Mac), as a path relative to it. Found by rescanning the folder.
        case folder(sourceID: String, relativePath: String)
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

/// A folder the person added (Mac: Movies, an external drive). Rescanned so new videos appear on their own.
struct LocalFolderSource: Codable, Hashable, Identifiable {

    let id: String
    var name: String
    var bookmark: Data
    var lastKnownPath: String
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

    /// Couchfin rule (no server to decide): watched past 90%, or with 5 minutes or less left (`PlayedNearEnd`).
    static func isPastWatchedThreshold(position: Double, duration: Double?) -> Bool {
        guard let duration, duration > 0 else { return false }

        if position >= duration * 0.9 {
            return true
        }
        return PlayedNearEnd.isPlayed(position: position, runtime: duration)
    }
}

@MainActor
@Observable
final class LocalMediaLibrary {

    static let shared = LocalMediaLibrary()

    nonisolated static let videoExtensions: Set<String> = [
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
    private(set) var folderSources: [LocalFolderSource] = []
    private(set) var progress: [String: LocalPlaybackProgress] = [:]

    /// Set when a file arrives via "Open in Couchfin". The On This Device screen plays it and clears it.
    var pendingPlaybackFileID: String?

    @ObservationIgnored
    private var accessedURLs: [String: URL] = [:]
    /// Added folders stay open while the app runs; their videos are reached through them.
    @ObservationIgnored
    private var accessedFolders: [String: URL] = [:]
    @ObservationIgnored
    private let logger = Logger.couchfin()

    private struct Snapshot: Codable {

        var files: [LocalMediaFile]
        var progress: [String: LocalPlaybackProgress]
        var folderSources: [LocalFolderSource]?
    }

    private init() {
        load()
        refresh()
    }

    /// Rescans Couchfin's own folder and every added folder.
    func refresh() {
        scanDocuments()

        guard folderSources.isNotEmpty else { return }

        Task {
            await scanFolderSources()
        }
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

        for url in urls {
            if Self.isDirectory(url) {
                // Couchfin's own folder (or one inside it) is already listed in full.
                if documentsRelativePath(for: url) != nil || Self.isDocumentsDirectory(url) {
                    scanDocuments()
                } else {
                    addFolder(url)
                }
                continue
            }

            guard Self.videoExtensions.contains(url.pathExtension.lowercased()) else { continue }

            let path = url.standardizedFileURL.path

            if let existing = files.first(where: { $0.isInAddedFolder && Self.samePath($0.lastKnownPath, path) }) {
                ids.append(existing.id)
                continue
            }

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
                let bookmark = try Self.bookmark(for: url)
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

    /// Videos inside an added folder are listed by the folder; remove the folder instead.
    func canRemove(_ file: LocalMediaFile) -> Bool {
        !file.isInAddedFolder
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

        case let .folder(sourceID, relative):
            let folder = try beginFolderAccess(sourceID: sourceID)
            let url = folder.appendingPathComponent(relative)
            guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }

            return url

        case let .bookmark(data):
            var isStale = false
            let url = try Self.resolve(bookmark: data, isStale: &isStale)
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }

            accessedURLs[file.id] = url

            if let index = files.firstIndex(where: { $0.id == file.id }) {
                if isStale, let refreshed = try? Self.bookmark(for: url) {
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

    private static func isDocumentsDirectory(_ url: URL) -> Bool {
        guard let documents = documentsDirectory?.standardizedFileURL.resolvingSymlinksInPath().path else { return false }

        return url.standardizedFileURL.resolvingSymlinksInPath().path == documents
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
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
        folderSources = snapshot.folderSources ?? []
    }

    private func save() {
        guard let url = Self.storeURL else { return }

        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Snapshot(files: files, progress: progress, folderSources: folderSources))
            try data.write(to: url, options: .atomic)
        } catch {
            logger.error("Unable to save local library: \(error.localizedDescription)")
        }
    }
}

// MARK: - Bookmarks

extension LocalMediaLibrary {

    /// A Mac app is sandboxed: only a security-scoped bookmark reopens a file or folder after relaunch.
    nonisolated static func bookmark(for url: URL) throws -> Data {
        #if os(macOS)
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
        #else
        try url.bookmarkData()
        #endif
    }

    nonisolated static func resolve(bookmark: Data, isStale: inout Bool) throws -> URL {
        #if os(macOS)
        try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        #else
        try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
        #endif
    }
}

// MARK: - Added folders

extension LocalMediaFile {

    var isInAddedFolder: Bool {
        if case .folder = location {
            return true
        }
        return false
    }
}

extension LocalMediaLibrary {

    func folderSource(id: String) -> LocalFolderSource? {
        folderSources.first { $0.id == id }
    }

    /// Adds a folder and lists every video inside it, including subfolders.
    func addFolder(_ url: URL) {
        let path = url.standardizedFileURL.path

        guard !folderSources.contains(where: { $0.lastKnownPath == path }) else {
            refresh()
            return
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let source = try LocalFolderSource(
                id: UUID().uuidString,
                name: url.lastPathComponent,
                bookmark: Self.bookmark(for: url),
                lastKnownPath: path
            )
            folderSources.append(source)
            save()

            Task {
                await scanFolderSources()
            }
        } catch {
            logger.error("Unable to bookmark local folder: \(error.localizedDescription)")
        }
    }

    /// Stops listing a folder. Nothing is deleted from disk.
    func removeFolderSource(id: String) {
        accessedFolders.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()

        let removedIDs = Set(files.filter { $0.folderSourceID == id }.map(\.id))
        files.removeAll { removedIDs.contains($0.id) }
        for fileID in removedIDs {
            progress[fileID] = nil
        }
        folderSources.removeAll { $0.id == id }
        save()
    }

    /// The URL of an added folder, with access kept open while the app runs.
    func beginFolderAccess(sourceID: String) throws -> URL {
        if let url = accessedFolders[sourceID] {
            return url
        }

        guard let index = folderSources.firstIndex(where: { $0.id == sourceID }) else { throw CocoaError(.fileNoSuchFile) }

        var isStale = false
        let url = try Self.resolve(bookmark: folderSources[index].bookmark, isStale: &isStale)
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }

        accessedFolders[sourceID] = url

        if isStale, let refreshed = try? Self.bookmark(for: url) {
            folderSources[index].bookmark = refreshed
        }
        folderSources[index].lastKnownPath = url.standardizedFileURL.path
        save()

        return url
    }

    /// Lists the videos in every added folder off the main thread, then updates the library.
    /// A folder that cannot be reached (drive unplugged) keeps its last list.
    func scanFolderSources() async {
        for source in folderSources {
            guard let folder = try? beginFolderAccess(sourceID: source.id) else { continue }

            let found = await Task.detached(priority: .utility) {
                Self.videos(in: folder)
            }.value

            // The folder may have been removed while scanning.
            guard folderSources.contains(where: { $0.id == source.id }) else { continue }

            let foundPaths = Set(found.map(\.relativePath))
            let known = Set(files.compactMap { file -> String? in
                guard case let .folder(sourceID, relative) = file.location, sourceID == source.id else { return nil }

                return relative
            })

            for video in found where !known.contains(video.relativePath) {
                files.append(LocalMediaFile(
                    id: "src-\(source.id)-\(video.relativePath)",
                    displayName: ((video.relativePath as NSString).lastPathComponent as NSString).deletingPathExtension,
                    location: .folder(sourceID: source.id, relativePath: video.relativePath),
                    lastKnownPath: folder.appendingPathComponent(video.relativePath).standardizedFileURL.path,
                    fileSize: video.size,
                    addedDate: .now
                ))
            }

            files.removeAll { file in
                guard case let .folder(sourceID, relative) = file.location, sourceID == source.id else { return false }

                return !foundPaths.contains(relative)
            }
        }

        mergeFilesIntoAddedFolders()
        save()
    }

    /// A video added on its own that is also inside an added folder is listed once, by the folder,
    /// keeping its watched state and resume point.
    private func mergeFilesIntoAddedFolders() {
        let members = files.filter(\.isInAddedFolder)

        for single in files where !single.isInAddedFolder && !isStoredInApp(single) {
            guard let member = members.first(where: { Self.samePath(single.lastKnownPath, $0.lastKnownPath ?? "") }) else { continue }

            if progress[member.id] == nil {
                progress[member.id] = progress[single.id]
            }
            progress[single.id] = nil
            endAccess(fileID: single.id)
            files.removeAll { $0.id == single.id }
        }
    }

    private nonisolated static func samePath(_ lhs: String?, _ rhs: String) -> Bool {
        guard let lhs else { return false }

        return URL(fileURLWithPath: lhs).resolvingSymlinksInPath().path == URL(fileURLWithPath: rhs).resolvingSymlinksInPath().path
    }

    private nonisolated static func videos(in folder: URL) -> [(relativePath: String, size: Int64?)] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        var videos: [(relativePath: String, size: Int64?)] = []

        for case let url as URL in enumerator where videoExtensions.contains(url.pathExtension.lowercased()) {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard path.hasPrefix(base + "/") else { continue }

            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            videos.append((String(path.dropFirst(base.count + 1)), size))
        }

        return videos
    }
}

extension LocalMediaFile {

    var folderSourceID: String? {
        if case let .folder(sourceID, _) = location {
            return sourceID
        }
        return nil
    }
}
