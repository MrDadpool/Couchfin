//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import FactoryKit
import Foundation
import JellyfinAPI

// MARK: - Play action

@MainActor
enum LocalFilePlayback {

    /// Starts a local file in the shared player. Works signed in or signed out.
    /// A local file already playing is replaced in the open player rather than stacking a second one.
    static func play(_ file: LocalMediaFile, present: @escaping @MainActor (NavigationRoute) -> Void) throws {
        // Fail early, on the list, if the file can no longer be opened.
        _ = try LocalMediaLibrary.shared.beginAccess(file)

        let manager = Container.shared.mediaPlayerManager()
        var intent = intent(for: file)

        if let current = manager.currentSession, current.hasActivePlayback, current.item.isCouchfinLocalFile {
            current.playNewItem(intent: intent)
            return
        }

        // Next and previous episode from file names; kept by the session across items.
        intent.queue = LocalEpisodeQueue()

        // Another (server) player is open: it closes when stopped, so present after it has gone.
        let wasPlaying = manager.hasActivePlayback

        let session = manager.play(
            intent: intent,
            userSession: Container.shared.currentUserSession(),
            progressReporter: LocalProgressReporter(),
            resolveItem: { intent, profile, _ in
                try await LocalFileResolver.resolve(intent, profile: profile)
            }
        )

        if wasPlaying {
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                present(.videoPlayer(session: session))
            }
        } else {
            present(.videoPlayer(session: session))
        }
    }
}

extension LocalFilePlayback {

    /// What to play for a device file, starting from its saved position. File access begins when it resolves.
    static func intent(for file: LocalMediaFile) -> PlaybackIntent {
        let progress = LocalMediaLibrary.shared.progress[file.id]

        var item = BaseItemDto()
        item.id = file.itemID
        item.name = file.displayName
        item.type = .video
        item.mediaType = .video

        var userData = UserItemDataDto(key: file.itemID)
        userData.isPlayed = progress?.isWatched
        if let position = progress?.positionSeconds, position >= 1 {
            userData.playbackPositionTicks = Duration.seconds(position).ticks
        }
        item.userData = userData

        return PlaybackIntent(item: item)
    }
}

// MARK: - Resolver

/// Builds a playable item from a local file. Mirrors what the server's playback-info response provides.
@MainActor
enum LocalFileResolver {

    static func resolve(
        _ intent: PlaybackIntent,
        profile: PlaybackProfile
    ) async throws -> MediaPlayerItem {
        // Couchfin: network share files share the device-file player, queue and progress.
        if let shareFileID = ShareFile.fileID(fromItemID: intent.item.id) {
            return try await ShareFileResolver.resolve(fileID: shareFileID, intent, profile: profile)
        }

        guard let itemID = intent.item.id,
              let file = LocalMediaLibrary.shared.file(id: String(itemID.dropFirst(CouchfinLocalItem.idPrefix.count)))
        else { throw ErrorMessage(L10n.unknownError) }

        let url = try LocalMediaLibrary.shared.beginAccess(file)
        let probe = await LocalMediaProbe.probe(url)
        try Task.checkCancellation()

        let preferences = MediaPlaybackPreferences.current
        let sidecars = await LocalSidecarSubtitles.streams(forVideoAt: url, after: probe.streams)
        try Task.checkCancellation()
        let streams = probe.streams + sidecars
        let audioStreams = streams.filter { $0.type == .audio }

        var source = MediaSourceInfo()
        source.id = file.id
        source.name = file.displayName
        source.path = url.path
        source.protocol = .file
        source.container = url.pathExtension.lowercased()
        source.size = file.fileSize.map(Int.init)
        source.isSupportsDirectPlay = true
        source.isSupportsDirectStream = false
        source.isSupportsTranscoding = false
        source.mediaStreams = streams
        source.runTimeTicks = probe.durationSeconds.map { Duration.seconds($0).ticks }
        // The file's own default, as Jellyfin would report it. The shared preferences then rank by language.
        source.defaultAudioStreamIndex = (audioStreams.first { $0.isDefault == true } ?? audioStreams.first)?.index

        let audioIndex = preferences.selection(in: source).audio
        let audioLanguage = audioStreams.first { $0.index == audioIndex }?.language
        source.defaultSubtitleStreamIndex = preferences.localDefaultSubtitle(in: streams, audioLanguage: audioLanguage)

        var item = intent.item
        item.runTimeTicks = source.runTimeTicks
        item.mediaSources = [source]

        var configuration = intent.configuration
        configuration.prepare(for: item, source: source, profile: profile, preferences: preferences)
        configuration.finish(source: source, initialSource: source)

        let deviceProfile = profile.deviceProfile(
            configuration: configuration,
            maxBitrate: Int(Int32.max),
            mediaSource: source
        )

        return MediaPlayerItem(
            baseItem: item,
            mediaSource: source,
            playSessionID: UUID().uuidString,
            url: url,
            configuration: configuration,
            deviceProfile: deviceProfile,
            chapters: [],
            temporaryFiles: PlaybackTemporaryFiles(accessToken: nil),
            previewImageProvider: nil
        )
    }
}

// MARK: - Progress

/// Saves the resume point on the device: every 5 seconds, on pause, after a seek, when the app leaves the
/// foreground, and on stop.
@MainActor
final class LocalProgressReporter: MediaProgressReporting {

    weak var mediaSession: MediaSession?

    /// The file currently playing. A session can move between local files ("Open in" while playing).
    private var fileID: String?
    private var timer: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var isActive = false

    init() {}

    /// File access stays open across re-resolutions (track or bitrate changes) and closes with the session.
    isolated deinit {
        timer?.cancel()
        if let fileID {
            LocalMediaLibrary.shared.endAccess(fileID: fileID)
        }
    }

    func start(_ item: MediaPlayerItem) {
        let newFileID = item.baseItem.id.map { String($0.dropFirst(CouchfinLocalItem.idPrefix.count)) }

        if let fileID, fileID != newFileID {
            LocalMediaLibrary.shared.endAccess(fileID: fileID)
        }

        fileID = newFileID
        isActive = true
        save()

        timer?.cancel()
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
        timer?.cancel()
        timer = nil
        cancellables.removeAll()

        if isActive {
            save()
            isActive = false
        }
    }

    func reportNow() {
        guard isActive else { return }

        save()
    }

    private func save() {
        guard let mediaSession, let fileID else { return }

        LocalMediaLibrary.shared.recordProgress(
            fileID: fileID,
            position: mediaSession.observedSeconds.seconds,
            duration: mediaSession.duration?.seconds
        )
    }
}
