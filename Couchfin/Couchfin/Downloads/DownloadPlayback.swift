//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import CouchfinKit
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import UIKit

/// Couchfin: plays finished downloads from the file on this device (Phase 1 M3).
///
/// - Any play button uses the download when one has finished: the player's item resolver checks first and
///   streams from the server only when there is no file.
/// - Progress is saved on the device as well as reported to the server, so offline viewing keeps its place
///   and is sent to the server once it can be reached.
@MainActor
enum DownloadPlayback {

    private static let logger = Logger.couchfin()
    private static var progressStores: [DownloadManager.Owner: OfflineProgressStore] = [:]
    private static var isSyncing = false

    // MARK: Lookup

    /// The finished download of `item` for the signed-in user, with its file still on the device.
    static func download(of item: BaseItemDto) -> (record: DownloadRecord, url: URL)? {
        guard let itemID = item.id else { return nil }

        let manager = Container.shared.downloadManager()
        guard let record = manager.record(itemID: itemID), let url = manager.mediaURL(for: record) else { return nil }

        return (record, url)
    }

    static func hasDownload(_ item: BaseItemDto) -> Bool {
        download(of: item) != nil
    }

    // MARK: Play

    /// What to play for a download row: the saved item, starting from the newest saved position.
    static func intent(for record: DownloadRecord) -> PlaybackIntent? {
        guard let item = try? JSONDecoder().decode(BaseItemDto.self, from: record.itemSnapshot) else { return nil }

        return PlaybackIntent(item: item)
    }

    // MARK: Resolver

    /// The player's item resolver: the download when there is one, otherwise the server stream.
    static let resolver: MediaSession.ItemResolver = { intent, profile, userSession in
        if let download = download(of: intent.item) {
            return try await resolve(intent, record: download.record, url: download.url, profile: profile)
        }

        return try await MediaSession.serverResolver(intent, profile, userSession)
    }

    /// Builds a playable item from a downloaded file. Streams come from the file itself (a transcoded download
    /// keeps only the tracks it was made with), and saved subtitle files are added as external tracks.
    private static func resolve(
        _ intent: PlaybackIntent,
        record: DownloadRecord,
        url: URL,
        profile: PlaybackProfile
    ) async throws -> MediaPlayerItem {
        let probe = await LocalMediaProbe.probe(url)
        try Task.checkCancellation()

        let preferences = MediaPlaybackPreferences.current
        var streams = probe.streams
        let audioStreams = streams.filter { $0.type == .audio }

        // Saved subtitle files, numbered after the file's own streams so indexes never collide.
        let manager = Container.shared.downloadManager()
        var nextIndex = (streams.compactMap(\.index).max() ?? -1) + 1
        for sidecar in record.sidecars {
            guard let fileURL = manager.contained(manager.fileURL(for: record, relativePath: sidecar.relativePath), in: record),
                  FileManager.default.fileExists(atPath: fileURL.path)
            else { continue }

            var stream = MediaStream()
            stream.type = .subtitle
            stream.index = nextIndex
            stream.codec = sidecar.codec
            stream.language = sidecar.language
            stream.title = sidecar.title
            stream.displayTitle = sidecar.title ?? sidecar.language
            stream.isForced = sidecar.isForced
            stream.isDefault = sidecar.isDefault
            stream.isExternal = true
            stream.isTextSubtitleStream = true
            stream.deliveryMethod = .external
            stream.deliveryURL = fileURL.absoluteString
            streams.append(stream)
            nextIndex += 1
        }

        var source = MediaSourceInfo()
        source.id = record.mediaSourceID ?? record.id.itemID
        source.name = record.title
        source.path = url.path
        source.protocol = .file
        source.container = url.pathExtension.lowercased()
        source.size = record.bytesExpected.map(Int.init) ?? Int(record.bytesReceived)
        source.isSupportsDirectPlay = true
        source.isSupportsDirectStream = false
        source.isSupportsTranscoding = false
        source.mediaStreams = streams
        source.runTimeTicks = (probe.durationSeconds ?? record.runtimeSeconds).map { Duration.seconds($0).ticks }
        source.defaultAudioStreamIndex = (audioStreams.first { $0.isDefault == true } ?? audioStreams.first)?.index

        let audioIndex = preferences.selection(in: source).audio
        let audioLanguage = audioStreams.first { $0.index == audioIndex }?.language
        source.defaultSubtitleStreamIndex = preferences.localDefaultSubtitle(in: streams, audioLanguage: audioLanguage)

        var item = intent.item
        item.runTimeTicks = item.runTimeTicks ?? source.runTimeTicks
        item.mediaSources = [source]

        // Resume from whichever saved position is newer: this device's or the server's.
        if intent.configuration.startSeconds == nil {
            let local = await progressStore(for: record)?.entry(record.id.itemID)
            let position = ProgressSyncPlanner.resumePosition(local: local, server: serverProgress(of: item))
            var userData = item.userData ?? UserItemDataDto(key: record.id.itemID)
            userData.playbackPositionTicks = position >= 1 ? Duration.seconds(position).ticks : 0
            item.userData = userData
        }

        var configuration = intent.configuration
        configuration.prepare(for: item, source: source, profile: profile, preferences: preferences)
        configuration.finish(source: source, initialSource: source)

        let deviceProfile = profile.deviceProfile(
            configuration: configuration,
            maxBitrate: Int(Int32.max),
            mediaSource: source
        )

        logger.info(
            "Playing download from this device",
            metadata: [
                "item": .string(record.id.itemID),
                "file": .string(url.lastPathComponent),
                "subtitles": .stringConvertible(record.sidecars.count),
            ]
        )

        // Lock screen artwork: the image saved with the download, so it shows without the server.
        let artworkURL = Container.shared.downloadManager().artworkURL(for: record, preferring: ["primary", "series"])

        return MediaPlayerItem(
            baseItem: item,
            mediaSource: source,
            playSessionID: UUID().uuidString,
            url: url,
            configuration: configuration,
            deviceProfile: deviceProfile,
            chapters: [],
            temporaryFiles: PlaybackTemporaryFiles(accessToken: nil),
            previewImageProvider: nil,
            thumbnailProvider: { [item] in
                if let artworkURL, let image = UIImage(contentsOfFile: artworkURL.path) {
                    return image
                }

                return await item.getNowPlayingImage()
            }
        )
    }

    private static func serverProgress(of item: BaseItemDto) -> ServerProgress? {
        guard let userData = item.userData else { return nil }

        return ServerProgress(
            positionSeconds: userData.playbackPositionTicks.map { Duration.ticks($0).seconds } ?? 0,
            isPlayed: userData.isPlayed ?? false,
            lastPlayedDate: userData.lastPlayedDate
        )
    }

    // MARK: Progress

    static func progressStore(for record: DownloadRecord) -> OfflineProgressStore? {
        guard record.id.isSafeForPaths else { return nil }

        return progressStore(for: DownloadManager.Owner(serverID: record.id.serverID, userID: record.id.userID))
    }

    static func progressStore(for owner: DownloadManager.Owner) -> OfflineProgressStore {
        if let store = progressStores[owner] {
            return store
        }

        let fileURL = Container.shared
            .downloadManager()
            .userFolder(for: owner)
            .appending(path: "progress.json", directoryHint: .notDirectory)
        let store = OfflineProgressStore(fileURL: fileURL)
        progressStores[owner] = store
        return store
    }

    /// Sends positions saved while offline to the server. The newer side wins: a position the server got
    /// later (from another device) is kept and replaces the one saved here.
    static func syncProgress() {
        guard !isSyncing,
              let session = Container.shared.currentUserSession(),
              let owner = Container.shared.downloadManager().currentOwner
        else { return }

        isSyncing = true
        let store = progressStore(for: owner)
        let client = session.client
        let userID = session.user.id

        Task {
            defer { isSyncing = false }

            for entry in await store.pendingSync() {
                guard let response = try? await client.send(Paths.getItemUserData(itemID: entry.itemID, userID: userID)) else {
                    // Server not reachable: try again later.
                    return
                }

                let userData = response.value
                let server = ServerProgress(
                    positionSeconds: userData.playbackPositionTicks.map { Duration.ticks($0).seconds } ?? 0,
                    isPlayed: userData.isPlayed ?? false,
                    lastPlayedDate: userData.lastPlayedDate
                )

                switch ProgressSyncPlanner.plan(local: entry, server: server) {
                case let .pushLocal(local):
                    var body = UpdateUserItemDataDto()
                    body.isPlayed = local.isPlayed
                    body.lastPlayedDate = local.updatedAt
                    body.playbackPositionTicks = local.isPlayed ? 0 : Duration.seconds(local.positionSeconds).ticks
                    guard await (try? client.send(Paths.updateItemUserData(itemID: entry.itemID, userID: userID, body))) != nil
                    else { return }

                    try? await store.markSynced(itemID: entry.itemID, upTo: local.updatedAt)
                    logger.info("Sent offline progress to the server", metadata: ["item": .string(entry.itemID)])

                case let .takeServer(server):
                    try? await store.applyServer(
                        itemID: entry.itemID,
                        position: server.positionSeconds,
                        isPlayed: server.isPlayed,
                        lastPlayed: server.lastPlayedDate
                    )

                case .inSync:
                    try? await store.markSynced(itemID: entry.itemID, upTo: entry.updatedAt)
                }
            }
        }
    }
}

// MARK: - Progress reporter

/// Saves the position of a playing download on the device (every 5 seconds, on pause, after a seek, when the
/// app leaves the foreground, and on stop) and still reports to the server as usual.
@MainActor
final class DownloadProgressReporter: MediaProgressReporting {

    weak var mediaSession: MediaSession? {
        didSet { server?.mediaSession = mediaSession }
    }

    private let server: MediaProgressReporter?
    private var record: DownloadRecord?
    private var timer: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(server: MediaProgressReporter?) {
        self.server = server
    }

    isolated deinit {
        timer?.cancel()
    }

    func start(_ item: MediaPlayerItem) {
        server?.start(item)

        stopSaving()
        // Only downloads are saved here; a streamed episode later in the queue is reported to the server only.
        guard item.url.isFileURL, let download = DownloadPlayback.download(of: item.baseItem) else {
            record = nil
            return
        }

        record = download.record
        save()

        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }

                self?.save()
            }
        }

        Notifications[.applicationWillResignActive]
            .publisher
            .sink { [weak self] _ in self?.save() }
            .store(in: &cancellables)
    }

    func stop() {
        if record != nil {
            save()
            Task {
                // Give the store a moment to write, then send it if the server is reachable.
                try? await Task.sleep(for: .seconds(2))
                DownloadPlayback.syncProgress()
            }
        }
        stopSaving()
        record = nil
        server?.stop()

        // The server marks the episode watched from the stop report; auto-download then moves its window on.
        AutoDownloadManager.shared.scheduleRun(reason: "playback stopped", after: .seconds(8))
    }

    func reportNow() {
        save()
        server?.reportNow()
    }

    private func stopSaving() {
        timer?.cancel()
        timer = nil
        cancellables.removeAll()
    }

    private func save() {
        guard let mediaSession, let record, let store = DownloadPlayback.progressStore(for: record) else { return }

        let position = mediaSession.observedSeconds.seconds
        let runtime = mediaSession.duration?.seconds ?? record.runtimeSeconds
        let isPlayed = runtime.map {
            ResumeWindow().evaluate(position: position, runtime: $0).isPlayed || PlayedNearEnd.isPlayed(position: position, runtime: $0)
        } ?? false
        let itemID = record.id.itemID

        Task {
            try? await store.record(itemID: itemID, position: position, runtime: runtime, isPlayed: isPlayed, at: .now)
        }
    }
}
