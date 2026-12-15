//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import SwiftData

/// Couchfin: a TV show or anime David tracks, kept in iCloud (CloudKit through SwiftData).
///
/// CloudKit rules: no unique attributes and every property has a default, so the same show can arrive twice
/// from two devices; `TrackingStore` merges duplicates by `key`.
@Model
final class TrackedShow {

    /// `tvmaze:216` or `anilist:21`.
    var key: String = ""
    var sourceRaw: String = TrackingSource.tvmaze.rawValue
    var externalID: Int = 0

    var title: String = ""
    var posterURL: String?
    var overview: String?
    var network: String?
    var year: Int?
    var airingRaw: String = TrackingAiring.unknown.rawValue

    var listRaw: String = TrackingList.wantToWatch.rawValue

    /// TV: the last watched episode is `season` / `episode`. Anime: `episode` counts from 1 and `season` stays 1.
    var season: Int = 1
    var episode: Int = 0
    /// Anime: episodes in the whole series, when known.
    var totalEpisodes: Int?

    var nextEpisodeAt: Date?
    var nextEpisodeSeason: Int?
    var nextEpisodeNumber: Int?
    var nextEpisodeTitle: String?

    var notifiesOnRelease: Bool = true

    var addedAt: Date = Date.now
    var updatedAt: Date = Date.now
    var refreshedAt: Date?
    var completedAt: Date?

    init(_ show: CatalogShow, list: TrackingList) {
        key = show.key
        sourceRaw = show.source.rawValue
        externalID = show.id
        listRaw = list.rawValue
        apply(show)

        if list == .completed {
            completedAt = .now
        }
    }

    var source: TrackingSource {
        TrackingSource(rawValue: sourceRaw) ?? .tvmaze
    }

    var airing: TrackingAiring {
        TrackingAiring(rawValue: airingRaw) ?? .unknown
    }

    var list: TrackingList {
        get { TrackingList(rawValue: listRaw) ?? .wantToWatch }
        set {
            listRaw = newValue.rawValue
            completedAt = newValue == .completed ? (completedAt ?? .now) : nil
            updatedAt = .now
        }
    }

    var isAnime: Bool {
        source == .anilist
    }

    var poster: URL? {
        posterURL.flatMap(URL.init(string:))
    }

    /// The next episode's air time, if it is still ahead.
    var upcomingAirDate: Date? {
        guard let nextEpisodeAt, nextEpisodeAt > .now else { return nil }

        return nextEpisodeAt
    }

    /// Takes the latest catalog data; keeps David's list and progress.
    func apply(_ show: CatalogShow) {
        title = show.title
        posterURL = show.posterURL?.absoluteString
        overview = show.overview
        network = show.network
        year = show.year
        airingRaw = show.airing.rawValue
        totalEpisodes = show.totalEpisodes ?? totalEpisodes
        nextEpisodeAt = show.nextEpisode?.airDate
        nextEpisodeSeason = show.nextEpisode?.season
        nextEpisodeNumber = show.nextEpisode?.number
        nextEpisodeTitle = show.nextEpisode?.title
        refreshedAt = .now
    }

    /// Moves progress one episode on. TV wraps into the next season when `episodesInSeason` says the season ended.
    func markNextWatched(episodesInSeason: Int? = nil) {
        if let episodesInSeason, !isAnime, episode >= episodesInSeason {
            season += 1
            episode = 1
        } else {
            episode += 1
        }

        if list == .wantToWatch {
            list = .watching
        }

        if isAnime, let totalEpisodes, episode >= totalEpisodes, airing == .ended {
            list = .completed
        }

        updatedAt = .now
    }
}

enum TrackingSource: String, CaseIterable, Identifiable, Sendable {

    case tvmaze
    case anilist

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .tvmaze: L10n.tv
        case .anilist: L10n.anime
        }
    }

    var siteName: String {
        switch self {
        case .tvmaze: "TVmaze"
        case .anilist: "AniList"
        }
    }
}

enum TrackingList: String, CaseIterable, Identifiable, Sendable {

    case watching
    case wantToWatch
    case completed
    case dropped

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .watching: L10n.trackingWatching
        case .wantToWatch: L10n.trackingWantToWatch
        case .completed: L10n.trackingCompleted
        case .dropped: L10n.trackingDropped
        }
    }

    var systemImage: String {
        switch self {
        case .watching: "play.circle"
        case .wantToWatch: "bookmark"
        case .completed: "checkmark.circle"
        case .dropped: "xmark.circle"
        }
    }
}

enum TrackingAiring: String, Sendable {

    case airing
    case ended
    case upcoming
    case unknown

    var displayTitle: String {
        switch self {
        case .airing: L10n.trackingAiring
        case .ended: L10n.ended
        case .upcoming: L10n.trackingNotYetReleased
        case .unknown: L10n.unknown
        }
    }
}
