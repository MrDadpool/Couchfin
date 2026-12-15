//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Couchfin: a show as a catalog describes it, before or after it is tracked.
struct CatalogShow: Identifiable, Hashable, Sendable {

    struct Episode: Hashable, Sendable {

        var season: Int?
        var number: Int?
        var title: String?
        var airDate: Date?
    }

    var source: TrackingSource
    var id: Int
    var title: String
    var posterURL: URL?
    var overview: String?
    var network: String?
    var year: Int?
    var airing: TrackingAiring
    /// Anime: episodes in the whole series, when known.
    var totalEpisodes: Int?
    var nextEpisode: Episode?

    var key: String {
        "\(source.rawValue):\(id)"
    }
}

/// Couchfin: show info and air dates. TVmaze for TV and AniList for anime; neither needs a key.
enum ShowCatalog {

    static func search(_ query: String, in source: TrackingSource) async throws -> [CatalogShow] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isNotEmpty else { return [] }

        switch source {
        case .tvmaze: return try await TVmaze.search(query)
        case .anilist: return try await AniList.search(query)
        }
    }

    static func show(_ id: Int, in source: TrackingSource) async throws -> CatalogShow {
        switch source {
        case .tvmaze: try await TVmaze.show(id)
        case .anilist: try await AniList.show(id)
        }
    }

    /// TV only: episodes per season, to roll progress into the next season.
    static func episodesPerSeason(tvmazeID: Int) async throws -> [Int: Int] {
        try await TVmaze.episodesPerSeason(tvmazeID)
    }

    fileprivate static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "Couchfin"]
        return URLSession(configuration: configuration)
    }()

    fileprivate static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        return data
    }
}

// MARK: - TVmaze

private enum TVmaze {

    struct Show: Decodable {

        struct Image: Decodable {

            var medium: String?
            var original: String?
        }

        struct Channel: Decodable {

            var name: String?
        }

        struct Embedded: Decodable {

            var nextepisode: EpisodeDTO?
        }

        var id: Int
        var name: String
        var status: String?
        var premiered: String?
        var summary: String?
        var image: Image?
        var network: Channel?
        var webChannel: Channel?
        var _embedded: Embedded?
    }

    struct EpisodeDTO: Decodable {

        var season: Int?
        var number: Int?
        var name: String?
        var airstamp: String?
    }

    struct SearchResult: Decodable {

        var show: Show
    }

    static let base = URL(string: "https://api.tvmaze.com")!

    static func search(_ query: String) async throws -> [CatalogShow] {
        var components = URLComponents(url: base.appending(path: "search/shows"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        let data = try await ShowCatalog.data(for: URLRequest(url: components.url!))
        return try JSONDecoder().decode([SearchResult].self, from: data).map { map($0.show) }
    }

    static func show(_ id: Int) async throws -> CatalogShow {
        var components = URLComponents(url: base.appending(path: "shows/\(id)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "embed", value: "nextepisode")]
        let data = try await ShowCatalog.data(for: URLRequest(url: components.url!))
        return try map(JSONDecoder().decode(Show.self, from: data))
    }

    static func episodesPerSeason(_ id: Int) async throws -> [Int: Int] {
        let data = try await ShowCatalog.data(for: URLRequest(url: base.appending(path: "shows/\(id)/episodes")))
        let episodes = try JSONDecoder().decode([EpisodeDTO].self, from: data)
        return episodes.reduce(into: [:]) { counts, episode in
            guard let season = episode.season else { return }

            counts[season, default: 0] += 1
        }
    }

    static func map(_ show: Show) -> CatalogShow {
        let airing: TrackingAiring = switch show.status?.lowercased() {
        case "running": .airing
        case "ended": .ended
        case "in development", "to be determined": .upcoming
        default: .unknown
        }

        let next = show._embedded?.nextepisode.map { episode in
            CatalogShow.Episode(
                season: episode.season,
                number: episode.number,
                title: episode.name,
                airDate: episode.airstamp.flatMap(parseDate)
            )
        }

        return CatalogShow(
            source: .tvmaze,
            id: show.id,
            title: show.name,
            posterURL: (show.image?.original ?? show.image?.medium).flatMap(URL.init(string:)),
            overview: show.summary.map(stripHTML),
            network: show.network?.name ?? show.webChannel?.name,
            year: show.premiered.flatMap { Int($0.prefix(4)) },
            airing: airing,
            totalEpisodes: nil,
            nextEpisode: next
        )
    }

    static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}

// MARK: - AniList

private enum AniList {

    struct Response<T: Decodable>: Decodable {

        var data: T
    }

    struct PageData: Decodable {

        struct Page: Decodable {

            var media: [Media]
        }

        var Page: Page
    }

    struct MediaData: Decodable {

        var Media: Media
    }

    struct Media: Decodable {

        struct Title: Decodable {

            var romaji: String?
            var english: String?
        }

        struct Cover: Decodable {

            var large: String?
            var extraLarge: String?
        }

        struct Airing: Decodable {

            var airingAt: Int
            var episode: Int
        }

        struct Studios: Decodable {

            struct Node: Decodable {

                var name: String?
            }

            var nodes: [Node]?
        }

        var id: Int
        var title: Title
        var coverImage: Cover?
        var episodes: Int?
        var status: String?
        var seasonYear: Int?
        var description: String?
        var nextAiringEpisode: Airing?
        var studios: Studios?
    }

    static let endpoint = URL(string: "https://graphql.anilist.co")!

    static let fields = """
    id title { romaji english } coverImage { large extraLarge } episodes status seasonYear
    description(asHtml: false) nextAiringEpisode { airingAt episode } studios(isMain: true) { nodes { name } }
    """

    static func search(_ query: String) async throws -> [CatalogShow] {
        let graphQL = "query($search: String) { Page(perPage: 25) { media(search: $search, type: ANIME) { \(fields) } } }"
        let response: Response<PageData> = try await send(graphQL, variables: ["search": query])
        return response.data.Page.media.map(map)
    }

    static func show(_ id: Int) async throws -> CatalogShow {
        let graphQL = "query($id: Int) { Media(id: $id, type: ANIME) { \(fields) } }"
        let response: Response<MediaData> = try await send(graphQL, variables: ["id": id])
        return map(response.data.Media)
    }

    static func send<T: Decodable>(_ query: String, variables: [String: any Sendable]) async throws -> T {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let data = try await ShowCatalog.data(for: request)
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func map(_ media: Media) -> CatalogShow {
        let airing: TrackingAiring = switch media.status {
        case "RELEASING": .airing
        case "FINISHED", "CANCELLED": .ended
        case "NOT_YET_RELEASED": .upcoming
        default: .unknown
        }

        let next = media.nextAiringEpisode.map { airing in
            CatalogShow.Episode(
                season: nil,
                number: airing.episode,
                title: nil,
                airDate: Date(timeIntervalSince1970: TimeInterval(airing.airingAt))
            )
        }

        let cover = media.coverImage?.extraLarge ?? media.coverImage?.large

        return CatalogShow(
            source: .anilist,
            id: media.id,
            title: media.title.english ?? media.title.romaji ?? "",
            posterURL: cover.flatMap(URL.init(string:)),
            overview: media.description.map(stripHTML),
            network: media.studios?.nodes?.first?.name,
            year: media.seasonYear,
            airing: airing,
            totalEpisodes: media.episodes,
            nextEpisode: next
        )
    }
}

/// Both catalogs send light HTML (`<p>`, `<br>`, `<i>`).
private func stripHTML(_ string: String) -> String {
    string
        .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        .replacing("&amp;", with: "&")
        .replacing("&quot;", with: "\"")
        .replacing("&#039;", with: "'")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}
