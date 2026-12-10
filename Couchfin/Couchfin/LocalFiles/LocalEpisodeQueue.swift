//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Foundation

/// Couchfin: next and previous episode for device files, worked out from file names.
///
/// Files belong to the same show when their names, with the episode number and tags removed, match.
/// Handles `Show S01E02`, `Show 1x02`, `Show Episode 2`, `Show Ep 02` and fansub-style `[Group] Show - 02 [1080p]`.
@MainActor
@Observable
final class LocalEpisodeQueue: MediaPlayerQueue {

    private weak var mediaSession: MediaSession?

    let state: MediaPlayerQueueState = .content
    let items: [ItemEntry] = []
    let currentEntryID: ItemEntry.ID? = nil

    var nextItem: PlaybackIntent? {
        adjacentShareFile(after: true).map(SharePlayback.intent(for:))
            ?? adjacentFile(after: true).map(LocalFilePlayback.intent(for:))
    }

    var previousItem: PlaybackIntent? {
        adjacentShareFile(after: false).map(SharePlayback.intent(for:))
            ?? adjacentFile(after: false).map(LocalFilePlayback.intent(for:))
    }

    /// Couchfin: a network share file's neighbours come from its folder on the share.
    private func adjacentShareFile(after: Bool) -> ShareFile? {
        guard let fileID = ShareFile.fileID(fromItemID: mediaSession?.item.id),
              let file = ShareFileRegistry.shared.file(id: fileID)
        else { return nil }

        return ShareFileRegistry.shared.adjacentFile(to: file, after: after)
    }

    func observe(_ mediaSession: MediaSession) -> AnyCancellable {
        self.mediaSession = mediaSession

        return AnyCancellable { [weak self] in
            MainActor.assumeIsolated {
                self?.mediaSession = nil
            }
        }
    }

    func refresh() {}

    func select(_ entry: ItemEntry) {}

    private func adjacentFile(after: Bool) -> LocalMediaFile? {
        guard let itemID = mediaSession?.item.id,
              itemID.hasPrefix(CouchfinLocalItem.idPrefix)
        else { return nil }

        let library = LocalMediaLibrary.shared
        let currentID = String(itemID.dropFirst(CouchfinLocalItem.idPrefix.count))

        guard let current = library.file(id: currentID),
              let currentEpisode = LocalEpisodeName(current.displayName)
        else { return nil }

        let candidates = library.allFiles.compactMap { file -> (LocalMediaFile, LocalEpisodeName)? in
            guard file.id != current.id,
                  let episode = LocalEpisodeName(file.displayName),
                  episode.show == currentEpisode.show
            else { return nil }

            return (file, episode)
        }

        if after {
            return candidates
                .filter { $0.1 > currentEpisode }
                .min { $0.1 < $1.1 }?
                .0
        } else {
            return candidates
                .filter { $0.1 < currentEpisode }
                .max { $0.1 < $1.1 }?
                .0
        }
    }
}

/// A file name read as show, season and episode.
struct LocalEpisodeName: Comparable {

    /// Normalized show name: lowercased, tags and punctuation removed.
    let show: String
    let season: Int
    let episode: Int

    // Ordered from most to least specific. Each captures the episode, and some also the season.
    private nonisolated(unsafe) static let seasonEpisode = /(?i)\bS(\d{1,2})[\s._-]*E(\d{1,4})/
    private nonisolated(unsafe) static let crossFormat = /(?i)\b(\d{1,2})x(\d{1,4})\b/
    private nonisolated(unsafe) static let episodeWord = /(?i)\b(?:episode|ep)[\s._-]*(\d{1,4})\b/
    private nonisolated(unsafe) static let dashNumber = /\s-\s(\d{1,4})(?:v\d)?(?=[\s\[(._]|$)/
    private nonisolated(unsafe) static let bracketTag = /\[[^\]]*\]|\([^)]*\)|\{[^}]*\}/

    init?(_ displayName: String) {
        // Group and quality tags ("[SubsPlease]", "[1080p]", "(2024)") are not part of the show name.
        let name = (displayName as NSString)
            .deletingPathExtension
            .replacing(Self.bracketTag, with: " ")
            .replacing(/[._]/, with: " ")

        let show: Substring
        if let match = name.firstMatch(of: Self.seasonEpisode),
           let season = Int(match.1),
           let episode = Int(match.2) {
            show = name[..<match.range.lowerBound]
            self.season = season
            self.episode = episode
        } else if let match = name.firstMatch(of: Self.crossFormat),
                  let season = Int(match.1),
                  let episode = Int(match.2) {
            show = name[..<match.range.lowerBound]
            self.season = season
            self.episode = episode
        } else if let match = name.firstMatch(of: Self.episodeWord), let episode = Int(match.1) {
            show = name[..<match.range.lowerBound]
            self.season = 1
            self.episode = episode
        } else if let match = name.firstMatch(of: Self.dashNumber), let episode = Int(match.1) {
            show = name[..<match.range.lowerBound]
            self.season = 1
            self.episode = episode
        } else {
            return nil
        }

        let normalized = show
            .lowercased()
            .replacing(/[^\p{L}\p{N}]+/, with: " ")
            .trimmingCharacters(in: .whitespaces)

        guard !normalized.isEmpty else { return nil }

        self.show = normalized
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.season, lhs.episode) < (rhs.season, rhs.episode)
    }
}
