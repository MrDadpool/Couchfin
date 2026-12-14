//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

/// Jellyfin IDs for Plex objects. Prefixed so they never collide with saved Jellyfin or local data.
public enum PlexID: Equatable, Sendable {

    case item(String)
    case section(String)
    case person(String)
    case genre(String)
    case media(String)

    static let itemPrefix = "plex-"
    static let sectionPrefix = "plex-section-"
    static let personPrefix = "plex-person-"
    static let genrePrefix = "plex-genre-"
    static let mediaPrefix = "plex-media-"

    public var string: String {
        switch self {
        case let .item(key): Self.itemPrefix + key
        case let .section(key): Self.sectionPrefix + key
        case let .person(key): Self.personPrefix + key
        case let .genre(key): Self.genrePrefix + key
        case let .media(key): Self.mediaPrefix + key
        }
    }

    public init?(_ string: String) {
        // Longer prefixes first: every one starts with "plex-".
        for (prefix, make) in [
            (Self.sectionPrefix, PlexID.section),
            (Self.personPrefix, PlexID.person),
            (Self.genrePrefix, PlexID.genre),
            (Self.mediaPrefix, PlexID.media),
            (Self.itemPrefix, PlexID.item),
        ] where string.hasPrefix(prefix) {
            let key = String(string.dropFirst(prefix.count))
            guard key.isNotEmpty else { return nil }

            self = make(key)
            return
        }

        return nil
    }

    /// A Plex rating key from an item ID; nil for anything else.
    public static func ratingKey(_ string: String?) -> String? {
        guard let string, case let .item(key) = PlexID(string) else { return nil }

        return key
    }
}

/// Plex JSON to the Jellyfin DTOs the app already shows.
public enum PlexMapper {

    static let ticksPerMillisecond = 10000

    // MARK: Items

    public static func item(_ metadata: PlexMetadata, serverID: String?, token: String? = nil) -> BaseItemDto {
        var item = BaseItemDto()
        let kind = kind(of: metadata.type)
        let ratingKey = metadata.ratingKey

        item.id = ratingKey.map { PlexID.item($0).string }
        item.serverID = serverID
        item.name = metadata.title
        item.sortName = metadata.titleSort ?? metadata.title
        item.originalTitle = metadata.originalTitle
        item.overview = metadata.summary
        item.taglines = metadata.tagline.map { [$0] }
        item.type = kind
        item.mediaType = isPlayable(kind) ? .video : nil
        item.isFolder = !isPlayable(kind)
        item.locationType = .fileSystem
        item.productionYear = metadata.year
        item.premiereDate = metadata.originallyAvailableAt.flatMap(date(fromDay:))
        item.dateCreated = metadata.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        item.officialRating = metadata.contentRating
        item.communityRating = (metadata.audienceRating ?? metadata.rating).map { Float($0) }
        item.runTimeTicks = metadata.duration.map { $0 * ticksPerMillisecond }
        item.etag = metadata.key
        item.indexNumber = metadata.index
        item.childCount = metadata.childCount ?? (kind == .season ? metadata.leafCount : nil)
        item.recursiveItemCount = metadata.leafCount
        item.genres = metadata.genre.compactMap(\.tag)
        item.genreItems = metadata.genre.map { NameIDPair(id: $0.id.map { PlexID.genre($0).string }, name: $0.tag) }
        item.studios = metadata.studio.map { [NameIDPair(id: nil, name: $0)] }
        item.people = people(metadata)
        item.chapters = metadata.chapter.isEmpty ? nil : metadata.chapter.map {
            ChapterInfo(name: $0.tag, startPositionTicks: ($0.startTimeOffset ?? 0) * ticksPerMillisecond)
        }

        switch kind {
        case .season:
            item.parentIndexNumber = nil
            item.seriesID = metadata.parentRatingKey.map { PlexID.item($0).string }
            item.seriesName = metadata.parentTitle
            item.parentID = item.seriesID
            item.seriesPrimaryImageTag = metadata.parentThumb

        case .episode:
            item.parentIndexNumber = metadata.parentIndex
            item.seriesID = metadata.grandparentRatingKey.map { PlexID.item($0).string }
            item.seriesName = metadata.grandparentTitle
            item.seasonID = metadata.parentRatingKey.map { PlexID.item($0).string }
            item.seasonName = metadata.parentTitle
            item.parentID = item.seasonID
            item.seriesPrimaryImageTag = metadata.grandparentThumb

        default:
            item.parentID = metadata.librarySectionID.map { PlexID.section($0).string }
        }

        images(metadata, kind: kind, into: &item)
        item.userData = userData(metadata, kind: kind, itemID: item.id)

        if let media = metadata.media.first {
            item.container = media.part.first?.container ?? media.container
            item.width = media.width
            item.height = media.height
            item.videoType = isPlayable(kind) ? .videoFile : nil
        }

        if isPlayable(kind), metadata.media.isNotEmpty {
            item.mediaSources = metadata.media.map { mediaSource($0, metadata: metadata, token: token) }
            item.mediaStreams = item.mediaSources?.first?.mediaStreams
            item.hasSubtitles = item.mediaStreams?.contains { $0.type == .subtitle }
            item.canDownload = true
        }

        return item
    }

    /// A library section as a Jellyfin library (user view).
    public static func section(_ directory: PlexDirectory, serverID: String?) -> BaseItemDto {
        var item = BaseItemDto()
        item.id = directory.key.map { PlexID.section($0).string }
        item.serverID = serverID
        item.name = directory.title
        item.sortName = directory.title
        item.type = .collectionFolder
        item.collectionType = collectionType(of: directory.type)
        item.isFolder = true
        item.locationType = .fileSystem
        item.displayPreferencesID = item.id
        return item
    }

    public static func kind(of plexType: String?) -> BaseItemKind? {
        switch plexType {
        case "movie": .movie
        case "show": .series
        case "season": .season
        case "episode": .episode
        case "collection": .boxSet
        case "clip": .video
        case "artist": .musicArtist
        case "album": .musicAlbum
        case "track": .audio
        case "photo": .photo
        case "playlist": .playlist
        default: nil
        }
    }

    public static func collectionType(of sectionType: String?) -> CollectionType? {
        switch sectionType {
        case "movie": .movies
        case "show": .tvshows
        case "artist": .music
        case "photo": .photos
        default: nil
        }
    }

    /// Plex's `type` filter number for a Jellyfin item kind.
    public static func plexTypeNumber(of kind: BaseItemKind) -> Int? {
        switch kind {
        case .movie: 1
        case .series: 2
        case .season: 3
        case .episode: 4
        case .musicArtist: 8
        case .musicAlbum: 9
        case .audio: 10
        case .boxSet: 18
        default: nil
        }
    }

    static func isPlayable(_ kind: BaseItemKind?) -> Bool {
        switch kind {
        case .movie, .episode, .video: true
        default: false
        }
    }

    // MARK: Images

    /// The image tag carries the Plex image path itself (`/library/metadata/5/thumb/1700000000`), so the image URL
    /// can be rebuilt from the Jellyfin request alone. See `PlexURLRewriter`.
    static func images(_ metadata: PlexMetadata, kind: BaseItemKind?, into item: inout BaseItemDto) {
        var tags: [String: String] = [:]

        if let thumb = metadata.thumb {
            tags[ImageType.primary.rawValue] = thumb

            if kind == .episode {
                tags[ImageType.thumb.rawValue] = thumb
            }
        }

        if let logo = metadata.image.first(where: { $0.type == "clearLogo" })?.url {
            tags[ImageType.logo.rawValue] = logo
        }

        item.imageTags = tags.isEmpty ? nil : tags
        item.backdropImageTags = metadata.art.map { [$0] }

        switch kind {
        case .episode:
            if let art = metadata.grandparentArt ?? metadata.art {
                item.parentBackdropItemID = item.seriesID
                item.parentBackdropImageTags = [art]
            }
            item.primaryImageAspectRatio = 16.0 / 9.0

        case .season:
            if let art = metadata.art {
                item.parentBackdropItemID = item.seriesID
                item.parentBackdropImageTags = [art]
            }
            item.primaryImageAspectRatio = 2.0 / 3.0

        case .movie, .series, .boxSet:
            item.primaryImageAspectRatio = 2.0 / 3.0

        default:
            break
        }
    }

    // MARK: User data

    static func userData(_ metadata: PlexMetadata, kind: BaseItemKind?, itemID: String?) -> UserItemDataDto {
        var data = UserItemDataDto(key: metadata.ratingKey ?? "")
        data.itemID = itemID
        data.isFavorite = false

        switch kind {
        case .series, .season:
            let total = metadata.leafCount ?? 0
            let viewed = metadata.viewedLeafCount ?? 0
            data.unplayedItemCount = max(total - viewed, 0)
            data.isPlayed = total > 0 && viewed >= total
            data.playedPercentage = total > 0 ? Double(viewed) / Double(total) * 100 : nil

        default:
            let viewCount = metadata.viewCount ?? 0
            data.playCount = viewCount
            data.isPlayed = viewCount > 0
            data.playbackPositionTicks = (metadata.viewOffset ?? 0) * ticksPerMillisecond
            if let offset = metadata.viewOffset, let duration = metadata.duration, duration > 0 {
                data.playedPercentage = Double(offset) / Double(duration) * 100
            }
        }

        data.lastPlayedDate = metadata.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return data
    }

    // MARK: People

    static func people(_ metadata: PlexMetadata) -> [BaseItemPerson]? {
        func person(_ tag: PlexTag, kind: PersonKind) -> BaseItemPerson? {
            guard let name = tag.tag else { return nil }

            return BaseItemPerson(
                id: PlexID.person(tag.id ?? name).string,
                name: name,
                primaryImageTag: tag.thumb,
                role: tag.role,
                type: kind
            )
        }

        let people = metadata.role.compactMap { person($0, kind: .actor) }
            + metadata.director.compactMap { person($0, kind: .director) }
            + metadata.writer.compactMap { person($0, kind: .writer) }

        return people.isEmpty ? nil : people
    }

    // MARK: Media

    /// One Plex version (`Media`) as a Jellyfin media source. Plays the first part directly (original file).
    /// With a token, the stream and external subtitle addresses carry it; without one they are left out.
    public static func mediaSource(_ media: PlexMedia, metadata: PlexMetadata, token: String?) -> MediaSourceInfo {
        var source = MediaSourceInfo()
        let part = media.part.first

        source.id = media.id.map { PlexID.media($0).string }
        source.eTag = part?.id
        source.name = media.videoResolution.map { $0.allSatisfy(\.isNumber) ? "\($0)p" : $0.uppercased() } ?? metadata.title
        source.container = part?.container ?? media.container
        source.size = part?.size
        source.bitrate = media.bitrate.map { $0 * 1000 }
        source.runTimeTicks = (part?.duration ?? media.duration ?? metadata.duration).map { $0 * ticksPerMillisecond }
        source.protocol = .http
        source.type = .default
        source.videoType = .videoFile
        source.isRemote = false
        source.isSupportsDirectPlay = true
        source.isSupportsDirectStream = true
        source.isSupportsTranscoding = false
        source.isSupportsProbing = false

        // The file's path, with the token when known (playback info). Without one (item pages), the
        // downloader adds its own, so a download queued from an item page still has a file to fetch.
        if let key = part?.key {
            source.directStreamURL = token.map { withToken(key, token: $0) } ?? key
        }

        let streams = mediaStreams(part?.stream ?? [], token: token)
        source.mediaStreams = streams
        source.defaultAudioStreamIndex = (
            part?.stream.first { $0.streamType == 2 && $0.isSelected == true }
                ?? part?.stream.first { $0.streamType == 2 && $0.isDefault == true }
        ).flatMap { selected in streams.first { $0.type == .audio && $0.plexStreamID == selected.id }?.index }
            ?? streams.first { $0.type == .audio }?.index
        source.defaultSubtitleStreamIndex = part?.stream
            .first { $0.streamType == 3 && $0.isSelected == true }
            .flatMap { selected in streams.first { $0.type == .subtitle && $0.plexStreamID == selected.id }?.index } ?? -1

        return source
    }

    static let textSubtitleCodecs: Set<String> = ["srt", "subrip", "ass", "ssa", "vtt", "webvtt", "mov_text", "text", "smi"]

    /// Embedded streams keep the file's stream index (what mpv reports as the source index). External subtitle
    /// files have none, so they are numbered after the last embedded stream.
    static func mediaStreams(_ plexStreams: [PlexStream], token: String?) -> [MediaStream] {
        var nextExternalIndex = (plexStreams.compactMap(\.index).max() ?? -1) + 1

        return plexStreams.compactMap { plex in
            let type: MediaStreamType
            switch plex.streamType {
            case 1: type = .video
            case 2: type = .audio
            case 3: type = .subtitle
            default: return nil
            }

            var stream = MediaStream()
            stream.type = type
            stream.codec = plex.codec
            stream.language = plex.languageCode ?? plex.languageTag
            stream.title = plex.title
            stream.displayTitle = plex.extendedDisplayTitle ?? plex.displayTitle
            stream.isDefault = plex.isDefault ?? false
            stream.isForced = plex.isForced ?? false
            stream.isHearingImpaired = plex.isHearingImpaired ?? false
            stream.channels = plex.channels
            stream.channelLayout = plex.audioChannelLayout
            stream.bitRate = plex.bitrate.map { $0 * 1000 }
            stream.sampleRate = plex.samplingRate
            stream.width = plex.width
            stream.height = plex.height
            stream.realFrameRate = plex.frameRate.map { Float($0) }
            stream.averageFrameRate = stream.realFrameRate
            stream.profile = plex.profile
            stream.bitDepth = plex.bitDepth
            stream.colorTransfer = plex.colorTrc
            stream.colorPrimaries = plex.colorPrimaries
            stream.colorSpace = plex.colorSpace
            stream.comment = plex.id.map { plexStreamIDPrefix + $0 }

            if type == .video {
                switch plex.colorTrc {
                case "smpte2084":
                    stream.videoRange = .hdr
                    stream.videoRangeType = .hdr10

                case "arib-std-b67":
                    stream.videoRange = .hdr
                    stream.videoRangeType = .hlg

                default:
                    stream.videoRange = .sdr
                    stream.videoRangeType = .sdr
                }
            }

            let isExternal = type == .subtitle && plex.index == nil && plex.key != nil

            if type == .subtitle {
                let isText = plex.codec.map { textSubtitleCodecs.contains($0.lowercased()) } ?? false
                stream.isTextSubtitleStream = isText
                stream.isExternal = isExternal

                if isExternal {
                    stream.index = nextExternalIndex
                    nextExternalIndex += 1
                    stream.deliveryMethod = .external
                    if isText, let key = plex.key {
                        stream.deliveryURL = token.map { withToken(key, token: $0) } ?? key
                    }
                } else {
                    stream.index = plex.index
                    stream.deliveryMethod = .embed
                }
            } else {
                stream.index = plex.index
                stream.isExternal = false
            }

            return stream
        }
    }

    /// Plex's own stream ID rides in `comment`, so the bridge can tell Plex which track was picked.
    static let plexStreamIDPrefix = "plex-stream-"

    static func withToken(_ path: String, token: String) -> String {
        var components = URLComponents(string: path) ?? URLComponents()
        var query = components.queryItems ?? []
        query.removeAll { $0.name == "X-Plex-Token" }
        query.append(URLQueryItem(name: "X-Plex-Token", value: token))
        components.queryItems = query
        return components.string ?? path
    }

    // MARK: Dates

    static func date(fromDay string: String) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }

        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: components)
    }
}

extension MediaStream {

    var plexStreamID: String? {
        guard let comment, comment.hasPrefix(PlexMapper.plexStreamIDPrefix) else { return nil }

        return String(comment.dropFirst(PlexMapper.plexStreamIDPrefix.count))
    }
}

extension Collection {

    var isNotEmpty: Bool {
        !isEmpty
    }
}
