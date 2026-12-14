//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

/// The parts of a Jellyfin item query that map to Plex.
struct ItemsQuery: Sendable {

    var parentID: String?
    var ids: [String]
    var includeItemTypes: [BaseItemKind]
    var excludeItemTypes: [BaseItemKind]
    var isRecursive: Bool
    var searchTerm: String?
    var sortBy: [String]
    var isDescending: Bool
    var filters: [String]
    var isPlayed: Bool?
    var isFavorite: Bool?
    var genreIDs: [String]
    var personIDs: [String]
    var years: [String]
    var startIndex: Int
    var limit: Int?
    var seriesID: String?
    var seasonID: String?
    var season: Int?
    var startItemID: String?

    init(_ query: PlexQuery) {
        parentID = query.value("parentId")
        ids = query.values("ids")
        includeItemTypes = query.values("includeItemTypes").compactMap(BaseItemKind.init(rawValue:))
        excludeItemTypes = query.values("excludeItemTypes").compactMap(BaseItemKind.init(rawValue:))
        isRecursive = query.bool("recursive") ?? false
        searchTerm = query.value("searchTerm")
        sortBy = query.values("sortBy")
        isDescending = query.value("sortOrder")?.lowercased().hasPrefix("desc") == true
        filters = query.values("filters")
        isPlayed = query.bool("isPlayed")
        isFavorite = query.bool("isFavorite")
        genreIDs = query.values("genreIds")
        personIDs = query.values("personIds")
        years = query.values("years")
        startIndex = query.int("startIndex") ?? 0
        limit = query.int("limit")
        seriesID = query.value("seriesId")
        seasonID = query.value("seasonId")
        season = query.int("season")
        startItemID = query.value("startItemId")

        if filters.contains("IsPlayed") {
            isPlayed = true
        }
        if filters.contains("IsUnplayed") {
            isPlayed = false
        }
        if filters.contains("IsFavorite") {
            isFavorite = true
        }
    }

    var isResumable: Bool {
        filters.contains("IsResumable")
    }

    /// Plex paging, as query items (Plex reads them as headers or query items).
    var paging: [URLQueryItem] {
        var items = [URLQueryItem(name: "X-Plex-Container-Start", value: String(startIndex))]
        if let limit {
            items.append(URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)))
        }
        return items
    }

    /// Plex `sort` value for the first Jellyfin sort key.
    var plexSort: String? {
        let field: String? = switch sortBy.first {
        case "SortName", "Name", "SeriesSortName": "titleSort"
        case "DateCreated", "DateLastContentAdded": "addedAt"
        case "PremiereDate": "originallyAvailableAt"
        case "ProductionYear": "year"
        case "CommunityRating", "CriticRating": "audienceRating"
        case "DatePlayed": "lastViewedAt"
        case "Runtime": "duration"
        case "OfficialRating": "contentRating"
        case "PlayCount": "viewCount"
        case "IndexNumber", "ParentIndexNumber": "index"
        case "Random": "random"
        default: nil
        }

        guard let field else { return nil }

        return isDescending ? field + ":desc" : field
    }

    /// Keeps what Plex could not filter on the server.
    func keeps(_ item: BaseItemDto) -> Bool {
        if includeItemTypes.isNotEmpty, let type = item.type, !includeItemTypes.contains(type) {
            return false
        }
        if let type = item.type, excludeItemTypes.contains(type) {
            return false
        }
        if let isPlayed, (item.userData?.isPlayed ?? false) != isPlayed {
            return false
        }
        if isResumable, (item.userData?.playbackPositionTicks ?? 0) <= 0 {
            return false
        }
        return true
    }
}

extension PlexBridge {

    // MARK: Views

    func sections(context: Context) async throws -> [PlexDirectory] {
        let response: PlexResponse<PlexMediaContainer> = try await pms("/library/sections", context: context)
        return response.mediaContainer.directory
    }

    func serverID(context: Context) async -> String? {
        try? await publicInfo(context: context).id
    }

    func views(context: Context) async throws -> BaseItemDtoQueryResult {
        let sections = try await sections(context: context)
            .filter { ["movie", "show"].contains($0.type ?? "") }

        let items = sections.map { PlexMapper.section($0, serverID: nil) }
        return BaseItemDtoQueryResult(items: items, startIndex: 0, totalRecordCount: items.count)
    }

    // MARK: Items

    func items(_ query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        if query.isFavorite == true {
            return BaseItemDtoQueryResult(items: [], startIndex: query.startIndex, totalRecordCount: 0)
        }

        if query.ids.isNotEmpty {
            return try await result(byIDs: query.ids, query: query, context: context)
        }

        if let term = query.searchTerm, term.isNotEmpty {
            return try await search(term, query: query, context: context)
        }

        if let parentID = query.parentID, let parent = PlexID(parentID) {
            switch parent {
            case let .section(key):
                return try await sectionItems(key, query: query, context: context)
            case let .item(key):
                return try await children(of: key, query: query, context: context)
            default:
                return BaseItemDtoQueryResult(items: [], startIndex: query.startIndex, totalRecordCount: 0)
            }
        }

        // No parent: across the libraries that hold the asked-for kinds (or the libraries themselves).
        if query.includeItemTypes.isEmpty, !query.isRecursive {
            return try await views(context: context)
        }

        return try await acrossSections(query: query, context: context)
    }

    private func result(byIDs ids: [String], query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let keys = ids.compactMap(PlexID.ratingKey)
        var items: [BaseItemDto] = []

        if keys.isNotEmpty {
            let response: PlexResponse<PlexMediaContainer> = try await pms(
                "/library/metadata/\(keys.joined(separator: ","))",
                context: context
            )
            let byKey = Dictionary(
                response.mediaContainer.metadata.compactMap { metadata in metadata.ratingKey.map { ($0, metadata) } },
                uniquingKeysWith: { first, _ in first }
            )
            // Keep the order the app asked for.
            items = keys.compactMap { byKey[$0] }.map { PlexMapper.item($0, serverID: nil) }
        }

        let sectionKeys = ids.compactMap { id -> String? in
            if case let .section(key) = PlexID(id) {
                return key
            }
            return nil
        }

        if sectionKeys.isNotEmpty {
            items += try await sections(context: context)
                .filter { sectionKeys.contains($0.key ?? "") }
                .map { PlexMapper.section($0, serverID: nil) }
        }

        return BaseItemDtoQueryResult(items: items, startIndex: 0, totalRecordCount: items.count)
    }

    private func search(_ term: String, query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let response: PlexResponse<PlexMediaContainer> = try await pms(
            "/hubs/search",
            query: [
                URLQueryItem(name: "query", value: term),
                URLQueryItem(name: "limit", value: String(query.limit ?? 30)),
            ],
            context: context
        )

        let items = response.mediaContainer
            .hub
            .flatMap(\.metadata)
            .map { PlexMapper.item($0, serverID: nil) }
            .filter { $0.type != nil && query.keeps($0) }

        return BaseItemDtoQueryResult(items: items, startIndex: 0, totalRecordCount: items.count)
    }

    func sectionItems(_ key: String, query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let wantsCollections = query.includeItemTypes == [.boxSet]
        var plexQuery = query.paging

        if !wantsCollections {
            let numbers = Set(query.includeItemTypes.compactMap(PlexMapper.plexTypeNumber))
            if numbers.count == 1, let number = numbers.first {
                plexQuery.append(URLQueryItem(name: "type", value: String(number)))
            }
        }

        if let sort = query.plexSort {
            plexQuery.append(URLQueryItem(name: "sort", value: sort))
        }

        if query.isPlayed == false {
            plexQuery.append(URLQueryItem(name: "unwatched", value: "1"))
        }

        if query.isResumable {
            plexQuery.append(URLQueryItem(name: "inProgress", value: "1"))
        }

        let genres = query.genreIDs.compactMap { id -> String? in
            if case let .genre(key) = PlexID(id) {
                return key
            }
            return nil
        }
        if genres.isNotEmpty {
            plexQuery.append(URLQueryItem(name: "genre", value: genres.joined(separator: ",")))
        }

        let people = query.personIDs.compactMap { id -> String? in
            if case let .person(key) = PlexID(id), key.allSatisfy(\.isNumber) {
                return key
            }
            return nil
        }
        if people.isNotEmpty {
            plexQuery.append(URLQueryItem(name: "actor", value: people.joined(separator: ",")))
        }

        if query.years.isNotEmpty {
            plexQuery.append(URLQueryItem(name: "year", value: query.years.joined(separator: ",")))
        }

        let path = wantsCollections ? "/library/sections/\(key)/collections" : "/library/sections/\(key)/all"
        let response: PlexResponse<PlexMediaContainer> = try await pms(path, query: plexQuery, context: context)
        let container = response.mediaContainer

        let mapped = container.metadata.map { PlexMapper.item($0, serverID: nil) }
        let items = mapped.filter(query.keeps)
        let total = items.count == mapped.count
            ? container.totalSize ?? (query.startIndex + items.count)
            : query.startIndex + items.count

        return BaseItemDtoQueryResult(items: items, startIndex: query.startIndex, totalRecordCount: total)
    }

    private func children(of key: String, query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let wantsLeaves = query.isRecursive && query.includeItemTypes.contains(.episode)
        let path = wantsLeaves ? "/library/metadata/\(key)/allLeaves" : "/library/metadata/\(key)/children"

        var plexQuery = query.paging
        if let sort = query.plexSort, !wantsLeaves {
            plexQuery.append(URLQueryItem(name: "sort", value: sort))
        }

        let container: PlexMediaContainer
        do {
            let response: PlexResponse<PlexMediaContainer> = try await pms(path, query: plexQuery, context: context)
            container = response.mediaContainer
        } catch PlexError.status(404) {
            // Collections live under their own path on some servers.
            let response: PlexResponse<PlexMediaContainer> = try await pms(
                "/library/collections/\(key)/children",
                query: plexQuery,
                context: context
            )
            container = response.mediaContainer
        }

        let mapped = container.metadata.map { PlexMapper.item($0, serverID: nil) }
        let items = mapped.filter(query.keeps)
        let total = items.count == mapped.count
            ? container.totalSize ?? (query.startIndex + items.count)
            : query.startIndex + items.count

        return BaseItemDtoQueryResult(items: items, startIndex: query.startIndex, totalRecordCount: total)
    }

    private func acrossSections(query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let wanted = Set(query.includeItemTypes)
        let sections = try await sections(context: context).filter { section in
            switch section.type {
            case "movie": wanted.isEmpty || wanted.contains(.movie) || wanted.contains(.boxSet)
            case "show": wanted.isEmpty || !wanted.isDisjoint(with: [.series, .season, .episode, .boxSet])
            default: false
            }
        }

        // Each library is asked for its first page; the pages are merged and cut to the asked-for size.
        var unpaged = query
        unpaged.startIndex = 0
        unpaged.limit = query.limit.map { $0 + query.startIndex }

        var items: [BaseItemDto] = []
        var total = 0
        for section in sections {
            guard let key = section.key else { continue }

            let result = try await sectionItems(key, query: unpaged, context: context)
            items += result.items ?? []
            total += result.totalRecordCount ?? 0
        }

        if query.sortBy.first == "DateCreated" {
            items.sort { ($0.dateCreated ?? .distantPast) > ($1.dateCreated ?? .distantPast) }
        } else if query.sortBy.first == "DatePlayed" {
            items.sort { ($0.userData?.lastPlayedDate ?? .distantPast) > ($1.userData?.lastPlayedDate ?? .distantPast) }
        } else if query.plexSort == nil || query.sortBy.first == "SortName" || query.sortBy.first == "Name" {
            items.sort { ($0.sortName ?? "").localizedStandardCompare($1.sortName ?? "") == .orderedAscending }
            if query.isDescending {
                items.reverse()
            }
        }

        let page = Array(items.dropFirst(query.startIndex).prefix(query.limit ?? .max))
        return BaseItemDtoQueryResult(items: page, startIndex: query.startIndex, totalRecordCount: total)
    }

    // MARK: Single item

    func item(id: String, context: Context) async throws -> BaseItemDto {
        switch PlexID(id) {
        case let .item(key):
            return try await metadata(key, context: context).map { PlexMapper.item($0, serverID: nil) } ?? {
                throw PlexError.status(404)
            }()

        case let .section(key):
            guard let section = try await sections(context: context).first(where: { $0.key == key }) else {
                throw PlexError.status(404)
            }

            return PlexMapper.section(section, serverID: nil)

        default:
            throw PlexError.status(404)
        }
    }

    func metadata(_ key: String, context: Context) async throws -> PlexMetadata? {
        let response: PlexResponse<PlexMediaContainer> = try await pms(
            "/library/metadata/\(key)",
            query: [URLQueryItem(name: "includeChapters", value: "1")],
            context: context
        )

        if let metadata = response.mediaContainer.metadata.first, let duration = metadata.duration {
            await state.setDuration(duration, for: context.server.absoluteString + key)
        }

        return response.mediaContainer.metadata.first
    }

    func similar(id: String, limit: Int?, context: Context) async throws -> BaseItemDtoQueryResult {
        guard let key = PlexID.ratingKey(id) else { return BaseItemDtoQueryResult(items: [], startIndex: 0, totalRecordCount: 0) }

        let response: PlexResponse<PlexMediaContainer>? = try? await pms(
            "/library/metadata/\(key)/similar",
            query: [URLQueryItem(name: "count", value: String(limit ?? 12))],
            context: context
        )

        let items = (response?.mediaContainer.metadata ?? []).map { PlexMapper.item($0, serverID: nil) }
        return BaseItemDtoQueryResult(items: items, startIndex: 0, totalRecordCount: items.count)
    }

    // MARK: Home rows

    func latest(_ query: ItemsQuery, context: Context) async throws -> [BaseItemDto] {
        let limit = query.limit ?? 16
        let sectionKeys: [String] = if case let .section(key) = query.parentID.flatMap(PlexID.init) {
            [key]
        } else {
            try await sections(context: context)
                .filter { ["movie", "show"].contains($0.type ?? "") }
                .compactMap(\.key)
        }

        var items: [BaseItemDto] = []
        for key in sectionKeys {
            let response: PlexResponse<PlexMediaContainer> = try await pms(
                "/library/sections/\(key)/recentlyAdded",
                query: [
                    URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
                    URLQueryItem(name: "X-Plex-Container-Size", value: String(limit)),
                ],
                context: context
            )
            items += response.mediaContainer.metadata.map { PlexMapper.item($0, serverID: nil) }
        }

        return Array(
            items
                .filter(query.keeps)
                .sorted { ($0.dateCreated ?? .distantPast) > ($1.dateCreated ?? .distantPast) }
                .prefix(limit)
        )
    }

    /// Plex's On Deck holds both: started items (Jellyfin's resume row) and the next unwatched episode of each
    /// show in progress (Jellyfin's next-up row).
    private func onDeck(parentID: String?, context: Context) async throws -> [BaseItemDto] {
        let path: String = if case let .section(key) = parentID.flatMap(PlexID.init) {
            "/library/sections/\(key)/onDeck"
        } else {
            "/library/onDeck"
        }

        let response: PlexResponse<PlexMediaContainer> = try await pms(path, context: context)
        return response.mediaContainer.metadata.map { PlexMapper.item($0, serverID: nil) }
    }

    func resume(_ query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        let items = try await onDeck(parentID: query.parentID, context: context)
            .filter { ($0.userData?.playbackPositionTicks ?? 0) > 0 && query.keeps($0) }
            .sorted { ($0.userData?.lastPlayedDate ?? .distantPast) > ($1.userData?.lastPlayedDate ?? .distantPast) }

        let page = Array(items.dropFirst(query.startIndex).prefix(query.limit ?? .max))
        return BaseItemDtoQueryResult(items: page, startIndex: query.startIndex, totalRecordCount: items.count)
    }

    func nextUp(_ query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        if let seriesKey = PlexID.ratingKey(query.seriesID) {
            let response: PlexResponse<PlexMediaContainer> = try await pms("/library/metadata/\(seriesKey)/allLeaves", context: context)
            let episodes = response.mediaContainer.metadata.map { PlexMapper.item($0, serverID: nil) }
            let next = Self.nextEpisode(in: episodes)
            return BaseItemDtoQueryResult(items: next.map { [$0] } ?? [], startIndex: 0, totalRecordCount: next == nil ? 0 : 1)
        }

        let items = try await onDeck(parentID: query.parentID, context: context)
            .filter { $0.type == .episode && ($0.userData?.playbackPositionTicks ?? 0) == 0 }

        let page = Array(items.dropFirst(query.startIndex).prefix(query.limit ?? .max))
        return BaseItemDtoQueryResult(items: page, startIndex: query.startIndex, totalRecordCount: items.count)
    }

    /// The episode after the last watched one (a started episode counts), or the first unwatched one.
    static func nextEpisode(in episodes: [BaseItemDto]) -> BaseItemDto? {
        let ordered = episodes.sorted {
            ($0.parentIndexNumber ?? 0, $0.indexNumber ?? 0) < ($1.parentIndexNumber ?? 0, $1.indexNumber ?? 0)
        }

        if let started = ordered.last(where: { ($0.userData?.playbackPositionTicks ?? 0) > 0 && $0.userData?.isPlayed != true }) {
            return started
        }

        guard let lastWatched = ordered.lastIndex(where: { $0.userData?.isPlayed == true }) else {
            return ordered.first
        }

        return ordered[(lastWatched + 1)...].first { $0.userData?.isPlayed != true }
    }

    // MARK: Shows

    func seasons(seriesID: String, context: Context) async throws -> BaseItemDtoQueryResult {
        guard let key = PlexID.ratingKey(seriesID) else { throw PlexError.status(404) }

        let response: PlexResponse<PlexMediaContainer> = try await pms("/library/metadata/\(key)/children", context: context)
        let seasons = response.mediaContainer
            .metadata
            .map { PlexMapper.item($0, serverID: nil) }
            .filter { $0.type == .season }

        return BaseItemDtoQueryResult(items: seasons, startIndex: 0, totalRecordCount: seasons.count)
    }

    func episodes(seriesID: String, query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        var episodes: [BaseItemDto]

        if let seasonKey = PlexID.ratingKey(query.seasonID) {
            let response: PlexResponse<PlexMediaContainer> = try await pms("/library/metadata/\(seasonKey)/children", context: context)
            episodes = response.mediaContainer.metadata.map { PlexMapper.item($0, serverID: nil) }
        } else {
            guard let key = PlexID.ratingKey(seriesID) else { throw PlexError.status(404) }

            let response: PlexResponse<PlexMediaContainer> = try await pms("/library/metadata/\(key)/allLeaves", context: context)
            episodes = response.mediaContainer.metadata.map { PlexMapper.item($0, serverID: nil) }

            if let season = query.season {
                episodes = episodes.filter { $0.parentIndexNumber == season }
            }
        }

        episodes = episodes.filter { $0.type == .episode }

        if let startItemID = query.startItemID, let start = episodes.firstIndex(where: { $0.id == startItemID }) {
            episodes = Array(episodes[start...])
        }

        let page = Array(episodes.dropFirst(query.startIndex).prefix(query.limit ?? .max))
        return BaseItemDtoQueryResult(items: page, startIndex: query.startIndex, totalRecordCount: episodes.count)
    }

    // MARK: Genres

    func genres(_ query: ItemsQuery, context: Context) async throws -> BaseItemDtoQueryResult {
        guard case let .section(key) = query.parentID.flatMap(PlexID.init) else {
            return BaseItemDtoQueryResult(items: [], startIndex: 0, totalRecordCount: 0)
        }

        let response: PlexResponse<PlexMediaContainer> = try await pms("/library/sections/\(key)/genre", context: context)
        let genres = response.mediaContainer.directory.compactMap { directory -> BaseItemDto? in
            guard let id = directory.key, let name = directory.title else { return nil }

            var genre = BaseItemDto()
            genre.id = PlexID.genre(id).string
            genre.name = name
            genre.type = .genre
            genre.isFolder = true
            return genre
        }

        return BaseItemDtoQueryResult(items: genres, startIndex: 0, totalRecordCount: genres.count)
    }

    // MARK: Watched state

    func userData(id: String, context: Context) async throws -> UserItemDataDto {
        guard let key = PlexID.ratingKey(id), let metadata = try await metadata(key, context: context) else {
            throw PlexError.status(404)
        }

        return PlexMapper.userData(metadata, kind: PlexMapper.kind(of: metadata.type), itemID: id)
    }

    func setPlayed(id: String, played: Bool, context: Context) async throws -> UserItemDataDto {
        guard let key = PlexID.ratingKey(id) else { throw PlexError.status(404) }

        _ = try await pmsData(
            played ? "/:/scrobble" : "/:/unscrobble",
            query: [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            ],
            context: context
        )

        return try await userData(id: id, context: context)
    }

    func updateUserData(id: String, _ update: UpdateUserItemDataDto, context: Context) async throws -> UserItemDataDto {
        guard let key = PlexID.ratingKey(id) else { throw PlexError.status(404) }

        if let played = update.isPlayed {
            return try await setPlayed(id: id, played: played, context: context)
        }

        if let ticks = update.playbackPositionTicks {
            _ = try await pmsData(
                "/:/progress",
                query: [
                    URLQueryItem(name: "key", value: key),
                    URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
                    URLQueryItem(name: "time", value: String(ticks / PlexMapper.ticksPerMillisecond)),
                    URLQueryItem(name: "state", value: "stopped"),
                ],
                context: context
            )
        }

        return try await userData(id: id, context: context)
    }
}
