//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import CryptoKit
import FactoryKit
import Foundation
import JellyfinAPI

/// A video on a network share, as last seen in its folder's listing.
struct ShareFile: Hashable {

    /// Stable across launches: from the share and the file's path. Also the key of its saved progress.
    let id: String
    let shareID: String
    let entry: WebDAVEntry
    /// The videos in the same folder, for next and previous episode.
    let folderVideos: [WebDAVEntry]
    /// Subtitle files in the same folder (`Movie.en.srt`).
    let folderSubtitles: [WebDAVEntry]

    var displayName: String {
        (entry.name as NSString).deletingPathExtension
    }

    var itemID: String {
        CouchfinLocalItem.idPrefix + id
    }

    static let idPrefix = "share-"

    static func id(shareID: String, url: URL) -> String {
        let key = shareID + "|" + url.path(percentEncoded: false)
        let digest = Insecure.SHA1.hash(data: Data(key.utf8))
        return idPrefix + digest.map { String(format: "%02x", $0) }.joined().prefix(24)
    }

    /// The file ID from a player item ID, when the item is a share file.
    static func fileID(fromItemID itemID: String?) -> String? {
        guard let itemID, itemID.hasPrefix(CouchfinLocalItem.idPrefix) else { return nil }

        let fileID = String(itemID.dropFirst(CouchfinLocalItem.idPrefix.count))
        return fileID.hasPrefix(idPrefix) ? fileID : nil
    }
}

/// Share files the person has browsed this launch. Playback looks files up here; progress lives in
/// `LocalMediaLibrary` under the same IDs, so watched state and resume points survive relaunches.
@MainActor
final class ShareFileRegistry {

    static let shared = ShareFileRegistry()

    private var files: [String: ShareFile] = [:]

    private init() {}

    /// Records the videos of one folder listing and returns them in listing order.
    @discardableResult
    func register(_ entries: [WebDAVEntry], shareID: String) -> [ShareFile] {
        let videos = entries.filter(\.isVideo)
        let subtitles = entries.filter { !$0.isFolder && SidecarSubtitles.isSubtitleFile($0.name) }

        return videos.map { entry in
            let file = ShareFile(
                id: ShareFile.id(shareID: shareID, url: entry.url),
                shareID: shareID,
                entry: entry,
                folderVideos: videos,
                folderSubtitles: subtitles
            )
            files[file.id] = file
            return file
        }
    }

    func file(id: String) -> ShareFile? {
        files[id]
    }

    /// The next or previous episode in the same folder, by the episode numbers in the file names.
    func adjacentFile(to file: ShareFile, after: Bool) -> ShareFile? {
        guard let current = LocalEpisodeName(file.displayName) else { return nil }

        let candidates = file.folderVideos.compactMap { entry -> (ShareFile, LocalEpisodeName)? in
            let id = ShareFile.id(shareID: file.shareID, url: entry.url)
            guard id != file.id,
                  let candidate = files[id],
                  let episode = LocalEpisodeName(candidate.displayName),
                  episode.show == current.show
            else { return nil }

            return (candidate, episode)
        }

        if after {
            return candidates.filter { $0.1 > current }.min { $0.1 < $1.1 }?.0
        } else {
            return candidates.filter { $0.1 < current }.max { $0.1 < $1.1 }?.0
        }
    }
}

// MARK: - Play action

@MainActor
enum SharePlayback {

    /// Starts a share file in the shared player, like a device file: signed in or out, replacing a device or
    /// share file already playing rather than stacking a second player.
    static func play(_ file: ShareFile, present: @escaping @MainActor (NavigationRoute) -> Void) {
        let manager = Container.shared.mediaPlayerManager()
        var intent = intent(for: file)

        if let current = manager.currentSession, current.hasActivePlayback, current.item.isCouchfinLocalFile {
            current.playNewItem(intent: intent)
            return
        }

        intent.queue = LocalEpisodeQueue()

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

    static func intent(for file: ShareFile) -> PlaybackIntent {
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

@MainActor
enum ShareFileResolver {

    static func resolve(fileID: String, _ intent: PlaybackIntent, profile: PlaybackProfile) async throws -> MediaPlayerItem {
        guard let file = ShareFileRegistry.shared.file(id: fileID),
              let share = NetworkShareStore.shared.share(id: file.shareID)
        else { throw ErrorMessage(L10n.unknownError) }

        let credentials = NetworkShareStore.shared.credentials(for: share)
        let client = WebDAVClient(root: share.url, credentials: credentials)

        // The password only ever goes with files inside the share it belongs to.
        guard client.contains(file.entry.url) else { throw ErrorMessage(L10n.unknownError) }

        let probe = await probe(file, client: client)
        try Task.checkCancellation()

        let preferences = MediaPlaybackPreferences.current
        let streams = probe.streams + LocalSidecarSubtitles.streams(for: file, after: probe.streams)
        let audioStreams = streams.filter { $0.type == .audio }
        let url = file.entry.url

        var source = MediaSourceInfo()
        source.id = file.id
        source.name = file.displayName
        source.path = url.absoluteString
        source.protocol = .http
        source.isRemote = true
        source.container = url.pathExtension.lowercased()
        source.size = file.entry.size.map(Int.init)
        source.isSupportsDirectPlay = true
        source.isSupportsDirectStream = false
        source.isSupportsTranscoding = false
        source.mediaStreams = streams
        source.runTimeTicks = probe.durationSeconds.map { Duration.seconds($0).ticks }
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
            url: playbackURL(url, credentials: credentials),
            configuration: configuration,
            deviceProfile: deviceProfile,
            chapters: [],
            temporaryFiles: PlaybackTemporaryFiles(accessToken: nil),
            previewImageProvider: nil
        )
    }

    /// The player's HTTP client answers Basic and Digest challenges from credentials in the URL. Player logs
    /// redact URLs, and this URL is never stored.
    private static func playbackURL(_ url: URL, credentials: WebDAVCredentials?) -> URL {
        guard let credentials, var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }

        components.user = credentials.username
        components.password = credentials.password
        return components.url ?? url
    }

    /// Matroska tracks come from a few range requests, so English-first audio works as for device files.
    /// Other formats leave track choice to the player's language fallback.
    private static func probe(_ file: ShareFile, client: WebDAVClient) async -> LocalMediaProbe.Result {
        guard ["mkv", "mka", "mk3d", "webm"].contains(file.entry.url.pathExtension.lowercased()) else {
            return LocalMediaProbe.Result()
        }

        let url = file.entry.url

        let length: UInt64
        if let size = file.entry.size, size > 0 {
            length = UInt64(size)
        } else if let total = try? await client.read(url, offset: 0, length: 1).totalLength {
            length = total
        } else {
            return LocalMediaProbe.Result()
        }

        return await MatroskaProbe.probe(length: length) { offset, count in
            try await client.read(url, offset: offset, length: count).data
        }
    }
}
