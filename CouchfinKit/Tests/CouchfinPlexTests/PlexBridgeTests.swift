//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@testable import CouchfinPlex
import Foundation
import JellyfinAPI
import Testing

// MARK: - Fake Plex

/// Plex Media Server and plex.tv answering from fixtures, recording every request.
actor FakePlex {

    struct Answer {
        var status = 200
        var fixture: String?
        var body = ""
    }

    private(set) var requests: [URLRequest] = []
    private var answers: [String: Answer] = [:]

    /// `key` is "METHOD host/path", e.g. "GET pms/library/sections".
    func answer(_ key: String, fixture: String? = nil, status: Int = 200, body: String = "") {
        answers[key] = Answer(status: status, fixture: fixture, body: body)
    }

    func respond(to request: URLRequest) throws -> (Data, HTTPURLResponse) {
        requests.append(request)

        let url = request.url!
        let host = url.host == "plex.tv" ? "plex.tv" : url.host == "clients.plex.tv" ? "clients" : "pms"
        let key = "\(request.httpMethod ?? "GET") \(host)\(url.path)"
        let answer = answers[key] ?? Answer(status: 404)

        let data: Data = if let fixture = answer.fixture {
            try Data(contentsOf: Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures")!)
        } else {
            Data(answer.body.utf8)
        }

        return (data, HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
    }

    func lastRequest(path: String) -> URLRequest? {
        requests.last { $0.url?.path == path }
    }
}

extension PlexBridge {

    static func fake(_ plex: FakePlex) -> PlexBridge {
        PlexBridge(transport: { request in try await plex.respond(to: request) })
    }
}

let server = "http://10.0.0.5:32400"
let authorization = "MediaBrowser DeviceId=device-1, Device=Dad's iPhone, Client=Couchfin iOS, Version=1.2, Token=SERVER-TOKEN"

func request(_ pathAndQuery: String, token: Bool = true) -> PlexBridgeRequest {
    request("GET", pathAndQuery, token: token)
}

func request(_ method: String, _ pathAndQuery: String, token: Bool = true, body: Data? = nil) -> PlexBridgeRequest {
    PlexBridgeRequest(
        method: method,
        url: URL(string: server + pathAndQuery)!,
        headers: ["Authorization": token ? authorization : authorization.replacingOccurrences(of: ", Token=SERVER-TOKEN", with: "")],
        body: body
    )
}

func decode<T: Decodable>(_ type: T.Type, _ response: PlexBridgeResponse) throws -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(T.self, from: response.body)
}

func queryValue(_ request: URLRequest?, _ name: String) -> String? {
    request.flatMap { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value }
}

// MARK: - Mapping

struct PlexMappingTests {

    func fixture(_ name: String) throws -> PlexMediaContainer {
        let data = try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
        return try JSONDecoder().decode(PlexResponse<PlexMediaContainer>.self, from: data).mediaContainer
    }

    @Test
    func idsRoundTripAndNeverCollide() {
        #expect(PlexID("plex-101") == .item("101"))
        #expect(PlexID("plex-section-1") == .section("1"))
        #expect(PlexID("plex-person-88") == .person("88"))
        #expect(PlexID("plex-genre-5") == .genre("5"))
        #expect(PlexID("plex-media-201") == .media("201"))
        #expect(PlexID(PlexID.section("2").string) == .section("2"))
        #expect(PlexID("0123456789abcdef0123456789abcdef") == nil)
        #expect(PlexID("plex-") == nil)
        #expect(PlexID.ratingKey("plex-section-1") == nil)
    }

    @Test
    func movieMapsToJellyfinItem() throws {
        let metadata = try #require(try fixture("movie_detail").metadata.first)
        let item = PlexMapper.item(metadata, serverID: "abc123machine")

        #expect(item.id == "plex-101")
        #expect(item.type == .movie)
        #expect(item.mediaType == .video)
        #expect(item.isFolder == false)
        #expect(item.name == "Spirited Away")
        #expect(item.productionYear == 2001)
        #expect(item.runTimeTicks == 7_500_000 * 10000)
        #expect(item.officialRating == "PG")
        #expect(item.communityRating == 9.6)
        #expect(item.taglines == ["Nothing lasts forever"])
        #expect(item.genres == ["Animation"])
        #expect(item.genreItems?.first?.id == "plex-genre-5")
        #expect(item.studios?.first?.name == "Studio Ghibli")
        #expect(item.parentID == "plex-section-1")
        #expect(item.chapters?.map(\.startPositionTicks) == [0, 600_000 * 10000])

        // Image tags carry the Plex image path.
        #expect(item.imageTags?["Primary"] == "/library/metadata/101/thumb/1700000001")
        #expect(item.imageTags?["Logo"] == "/library/metadata/101/clearLogo/1700000003")
        #expect(item.backdropImageTags == ["/library/metadata/101/art/1700000002"])

        // Started, not finished.
        #expect(item.userData?.playbackPositionTicks == 1_500_000 * 10000)
        #expect(item.userData?.isPlayed == false)
        #expect(item.userData?.playedPercentage == 20)

        let people = try #require(item.people)
        #expect(people.first { $0.type == .actor }?.role == "Chihiro")
        #expect(people.first { $0.type == .director }?.name == "Hayao Miyazaki")
        #expect(people.first { $0.type == .actor }?.id == "plex-person-88")
    }

    @Test
    func listItemsDecodeLenientNumbers() throws {
        let items = try fixture("movies_all").metadata.map { PlexMapper.item($0, serverID: nil) }
        #expect(items.count == 2)
        // viewCount arrived as a string.
        #expect(items[0].userData?.playCount == 2)
        #expect(items[0].userData?.isPlayed == true)
        #expect(items[1].mediaSources == nil)
    }

    @Test
    func mediaSourceWithoutTokenHasNoAddresses() throws {
        let metadata = try #require(try fixture("movie_detail").metadata.first)
        let source = try #require(PlexMapper.item(metadata, serverID: nil).mediaSources?.first)

        #expect(source.directStreamURL == nil)
        #expect(source.mediaStreams?.contains { $0.deliveryURL != nil } == false)
    }

    @Test
    func mediaSourcePlaysOriginalFileWithToken() throws {
        let metadata = try #require(try fixture("movie_detail").metadata.first)
        let source = PlexMapper.mediaSource(metadata.media[0], metadata: metadata, token: "SERVER-TOKEN")

        #expect(source.id == "plex-media-201")
        #expect(source.directStreamURL == "/library/parts/301/1700000004/file.mkv?X-Plex-Token=SERVER-TOKEN")
        #expect(source.container == "mkv")
        #expect(source.size == 4_000_000_000)
        #expect(source.bitrate == 8_000_000)
        #expect(source.isSupportsDirectPlay == true)
        #expect(source.isSupportsTranscoding == false)
        #expect(source.transcodingURL == nil)
        #expect(source.name == "1080p")
    }

    @Test
    func streamsCarryLanguagesFlagsAndIndexes() throws {
        let metadata = try #require(try fixture("movie_detail").metadata.first)
        let source = PlexMapper.mediaSource(metadata.media[0], metadata: metadata, token: "SERVER-TOKEN")
        let streams = try #require(source.mediaStreams)

        let audio = streams.filter { $0.type == .audio }
        #expect(audio.map(\.language) == ["jpn", "eng"])
        #expect(audio.map(\.index) == [1, 2])
        #expect(audio[1].channels == 6)
        #expect(audio[1].channelLayout == "5.1(side)")

        // Plex's selected audio track is the default.
        #expect(source.defaultAudioStreamIndex == 2)
        #expect(source.defaultSubtitleStreamIndex == -1)

        let subtitles = streams.filter { $0.type == .subtitle }
        #expect(subtitles.count == 3)

        let forced = subtitles[0]
        #expect(forced.isForced == true)
        #expect(forced.isTextSubtitleStream == true)
        #expect(forced.isExternal == false)
        #expect(forced.deliveryMethod == .embed)
        #expect(forced.index == 3)

        let sdh = subtitles[1]
        #expect(sdh.isHearingImpaired == true)
        #expect(sdh.isTextSubtitleStream == false)

        // The external file is numbered after the last embedded stream and loads with the token.
        let external = subtitles[2]
        #expect(external.isExternal == true)
        #expect(external.index == 5)
        #expect(external.language == "spa")
        #expect(external.deliveryMethod == .external)
        #expect(external.deliveryURL == "/library/streams/406?X-Plex-Token=SERVER-TOKEN")
    }

    @Test
    func episodePointsAtSeasonAndShow() throws {
        let metadata = try #require(try fixture("episode_detail").metadata.first)
        let item = PlexMapper.item(metadata, serverID: nil)

        #expect(item.type == .episode)
        #expect(item.indexNumber == 1)
        #expect(item.parentIndexNumber == 2)
        #expect(item.seriesID == "plex-501")
        #expect(item.seriesName == "Good Show")
        #expect(item.seasonID == "plex-502")
        #expect(item.parentID == "plex-502")
        #expect(item.seriesPrimaryImageTag == "/library/metadata/501/thumb/1700000011")
        #expect(item.imageTags?["Thumb"] == "/library/metadata/503/thumb/1700000010")
        #expect(item.parentBackdropItemID == "plex-501")
        #expect(item.parentBackdropImageTags == ["/library/metadata/501/art/1700000012"])
        #expect(item.userData?.isPlayed == true)
    }

    @Test
    func showCountsUnwatchedEpisodes() throws {
        let metadata = try #require(try fixture("show_detail").metadata.first)
        let item = PlexMapper.item(metadata, serverID: nil)

        #expect(item.type == .series)
        #expect(item.isFolder == true)
        #expect(item.userData?.unplayedItemCount == 6)
        #expect(item.userData?.isPlayed == false)
        #expect(item.mediaSources == nil)
    }

    @Test
    func sectionsBecomeLibraries() throws {
        let sections = try fixture("sections").directory
        let movies = PlexMapper.section(sections[0], serverID: nil)
        let shows = PlexMapper.section(sections[1], serverID: nil)

        #expect(movies.id == "plex-section-1")
        #expect(movies.type == .collectionFolder)
        #expect(movies.collectionType == .movies)
        #expect(shows.collectionType == .tvshows)
    }

    @Test
    func nextEpisodeFollowsLastWatched() throws {
        let episodes = try fixture("show_leaves").metadata.map { PlexMapper.item($0, serverID: nil) }
        #expect(PlexBridge.nextEpisode(in: episodes)?.id == "plex-513")

        let unwatched = episodes.map { episode in
            var episode = episode
            episode.userData?.isPlayed = false
            return episode
        }
        #expect(PlexBridge.nextEpisode(in: unwatched)?.id == "plex-511")

        var started = unwatched
        started[3].userData?.playbackPositionTicks = 50000
        #expect(PlexBridge.nextEpisode(in: started)?.id == "plex-514")
    }
}

// MARK: - Image addresses

struct PlexURLRewriterTests {

    @Test
    func posterGoesToPlexResizer() throws {
        let url = URL(string: server + "/Items/plex-101/Images/Primary?maxWidth=300&quality=90&tag=/library/metadata/101/thumb/1700000001")!
        let rewritten = try #require(PlexURLRewriter.rewrite(url, token: "SERVER-TOKEN"))
        let items = URLComponents(url: rewritten, resolvingAgainstBaseURL: false)?.queryItems ?? []

        #expect(rewritten.host == "10.0.0.5")
        #expect(rewritten.port == 32400)
        #expect(rewritten.path == "/photo/:/transcode")
        #expect(items.first { $0.name == "url" }?.value == "/library/metadata/101/thumb/1700000001")
        #expect(items.first { $0.name == "width" }?.value == "300")
        #expect(items.first { $0.name == "height" }?.value == "900")
        #expect(items.first { $0.name == "X-Plex-Token" }?.value == "SERVER-TOKEN")
    }

    @Test
    func logoKeepsTransparency() throws {
        let url = URL(string: server + "/Items/plex-101/Images/Logo?maxWidth=400&tag=/library/metadata/101/clearLogo/1&format=Png")!
        let rewritten = try #require(PlexURLRewriter.rewrite(url, token: "T"))
        #expect(URLComponents(url: rewritten, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "format" && $0.value == "png" } == true)
    }

    @Test
    func noTagMeansNoImage() {
        let url = URL(string: server + "/Items/plex-101/Images/Primary?maxWidth=300")!
        #expect(PlexURLRewriter.rewrite(url, token: "T") == nil)
        #expect(PlexURLRewriter.rewrite(URL(string: server + "/Users/x/Images/Primary")!, token: "T") == nil)
    }

    @Test
    func otherAddressesPassThrough() {
        let url = URL(string: server + "/library/parts/301/1/file.mkv?X-Plex-Token=T")!
        #expect(PlexURLRewriter.rewrite(url, token: "T") == url)
    }

    @Test
    func castPhotosFromPlexMetadataAreResized() throws {
        let url = URL(string: server + "/Items/plex-person-88/Images/Primary?maxHeight=200&tag=https://metadata-static.plex.tv/people/rumi.jpg")!
        let rewritten = try #require(PlexURLRewriter.rewrite(url, token: "T"))
        #expect(rewritten.path == "/photo/:/transcode")
        #expect(URLComponents(url: rewritten, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value == "https://metadata-static.plex.tv/people/rumi.jpg")
    }
}

// MARK: - Bridge

struct PlexBridgeTests {

    @Test
    func readsTokenAndDeviceFromJellyfinHeader() {
        let context = Context(request: request("/Items"))
        #expect(context.token == "SERVER-TOKEN")
        #expect(context.clientIdentifier == "device-1")
        #expect(context.deviceName == "Dad's iPhone")
        #expect(context.server.absoluteString == server)
        #expect(context.plexHeaders(includeToken: true)["X-Plex-Client-Identifier"] == "device-1")

        let quoted = Context.authorizationFields(#"MediaBrowser Client="Couchfin", Token="abc""#)
        #expect(quoted["Token"] == "abc")
        #expect(quoted["Client"] == "Couchfin")
    }

    @Test
    func publicInfoSaysPlex() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/identity", fixture: "identity")
        await plex.answer("GET pms/", fixture: "root")

        let response = await PlexBridge.fake(plex).handle(request("/System/Info/Public"))
        let info = try decode(PublicSystemInfo.self, response)

        #expect(info.id == "abc123machine")
        #expect(info.productName == "Plex Media Server")
        #expect(info.serverName == "OTHERLAND")
        #expect(info.version == "1.41.3.9314")

        // /identity is asked without a token.
        #expect(await plex.lastRequest(path: "/identity")?.value(forHTTPHeaderField: "X-Plex-Token") == nil)
    }

    @Test
    func quickConnectIsPlexLinkSignIn() async throws {
        let plex = FakePlex()
        await plex.answer("POST plex.tv/api/v2/pins", fixture: "pin_new")
        await plex.answer("GET plex.tv/api/v2/pins/424242", fixture: "pin_done")
        await plex.answer("GET plex.tv/api/v2/user", fixture: "user")
        await plex.answer("GET clients/api/v2/resources", fixture: "resources")
        await plex.answer("GET pms/identity", fixture: "identity")
        await plex.answer("GET pms/library/sections", fixture: "sections")
        let bridge = PlexBridge.fake(plex)

        #expect(try decode(Bool.self, await bridge.handle(request("/QuickConnect/Enabled", token: false))))

        let started = try decode(QuickConnectResult.self, await bridge.handle(request("POST", "/QuickConnect/Initiate", token: false)))
        #expect(started.code == "AB12")
        #expect(started.secret == "plexpin-424242")
        #expect(queryValue(nil, "x") == nil)
        let pinRequest = await plex.lastRequest(path: "/api/v2/pins")
        #expect(pinRequest?.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "device-1")
        #expect(String(data: pinRequest?.httpBody ?? Data(), encoding: .utf8) == "strong=false")

        let state = try decode(QuickConnectResult.self, await bridge.handle(request("/QuickConnect/Connect?secret=plexpin-424242", token: false)))
        #expect(state.isAuthenticated == true)

        let body = try JSONEncoder().encode(QuickConnectDto(secret: "plexpin-424242"))
        let response = await bridge.handle(request("POST", "/Users/AuthenticateWithQuickConnect", token: false, body: body))
        let result = try decode(AuthenticationResult.self, response)

        // The server's own token, from the account's server list.
        #expect(result.accessToken == "SERVER-TOKEN")
        #expect(result.serverID == "abc123machine")
        #expect(result.user?.id == "f00dfeed")
        #expect(result.user?.name == "Dad")
        #expect(result.user?.policy?.isAdministrator == false)
        #expect(result.user?.policy?.enableLiveTvAccess == false)
        #expect(await plex.lastRequest(path: "/library/sections")?.value(forHTTPHeaderField: "X-Plex-Token") == "SERVER-TOKEN")
    }

    @Test
    func signInRefusesServerNotOnAccount() async throws {
        let plex = FakePlex()
        await plex.answer("GET plex.tv/api/v2/pins/7", body: #"{"id":7,"code":"ZZZZ","authToken":"ACCOUNT-TOKEN"}"#)
        await plex.answer("GET plex.tv/api/v2/user", fixture: "user")
        await plex.answer("GET clients/api/v2/resources", body: "[]")
        await plex.answer("GET pms/identity", fixture: "identity")

        let body = try JSONEncoder().encode(QuickConnectDto(secret: "plexpin-7"))
        let response = await PlexBridge.fake(plex).handle(request("POST", "/Users/AuthenticateWithQuickConnect", token: false, body: body))
        #expect(response.statusCode == 401)
    }

    @Test
    func userViewsAreVideoLibraries() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/sections", fixture: "sections")

        let result = try decode(BaseItemDtoQueryResult.self, await PlexBridge.fake(plex).handle(request("/UserViews?userId=f00dfeed")))
        #expect(result.items?.map(\.id) == ["plex-section-1", "plex-section-2"])
    }

    @Test
    func libraryPageAsksPlexForTypeSortAndPage() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/sections/1/all", fixture: "movies_all")

        let response = await PlexBridge.fake(plex).handle(request(
            "/Items?parentId=plex-section-1&includeItemTypes=Movie&sortBy=DateCreated&sortOrder=Descending&startIndex=20&limit=2&recursive=true"
        ))
        let result = try decode(BaseItemDtoQueryResult.self, response)

        #expect(result.items?.map(\.id) == ["plex-101", "plex-102"])
        #expect(result.totalRecordCount == 40)
        #expect(result.startIndex == 20)

        let sent = await plex.lastRequest(path: "/library/sections/1/all")
        #expect(queryValue(sent, "type") == "1")
        #expect(queryValue(sent, "sort") == "addedAt:desc")
        #expect(queryValue(sent, "X-Plex-Container-Start") == "20")
        #expect(queryValue(sent, "X-Plex-Container-Size") == "2")
        #expect(sent?.value(forHTTPHeaderField: "X-Plex-Token") == "SERVER-TOKEN")
        #expect(sent?.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test
    func itemsByIDKeepAskedOrder() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/metadata/102,101", fixture: "movies_all")

        let result = try decode(BaseItemDtoQueryResult.self, await PlexBridge.fake(plex).handle(request("/Items?ids=plex-102,plex-101")))
        #expect(result.items?.map(\.id) == ["plex-102", "plex-101"])
    }

    @Test
    func playbackInfoGivesDirectPlaySource() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/metadata/101", fixture: "movie_detail")

        let response = await PlexBridge.fake(plex).handle(request("POST", "/Items/plex-101/PlaybackInfo", body: Data("{}".utf8)))
        let info = try decode(PlaybackInfoResponse.self, response)

        #expect(info.playSessionID?.isEmpty == false)
        #expect(info.mediaSources?.first?.directStreamURL == "/library/parts/301/1700000004/file.mkv?X-Plex-Token=SERVER-TOKEN")
        #expect(info.mediaSources?.first?.mediaStreams?.count == 6)
    }

    @Test
    func progressReportsBecomePlexTimeline() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/metadata/101", fixture: "movie_detail")
        await plex.answer("GET pms/:/timeline", body: "")
        let bridge = PlexBridge.fake(plex)

        var progress = PlaybackStateInfo()
        progress.itemID = "plex-101"
        progress.positionTicks = 120_000 * 10000
        progress.isPaused = true

        let response = await bridge.handle(request("POST", "/Sessions/Playing/Progress", body: try JSONEncoder().encode(progress)))
        #expect(response.statusCode == 204)

        let sent = await plex.lastRequest(path: "/:/timeline")
        #expect(queryValue(sent, "ratingKey") == "101")
        #expect(queryValue(sent, "state") == "paused")
        #expect(queryValue(sent, "time") == "120000")
        #expect(queryValue(sent, "duration") == "7500000")

        var stop = PlaybackStopInfo()
        stop.itemID = "plex-101"
        stop.positionTicks = 130_000 * 10000
        _ = await bridge.handle(request("POST", "/Sessions/Playing/Stopped", body: try JSONEncoder().encode(stop)))
        #expect(queryValue(await plex.lastRequest(path: "/:/timeline"), "state") == "stopped")
    }

    @Test
    func markPlayedScrobbles() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/:/scrobble", body: "")
        await plex.answer("GET pms/:/unscrobble", body: "")
        await plex.answer("GET pms/library/metadata/503", fixture: "episode_detail")
        let bridge = PlexBridge.fake(plex)

        let played = try decode(UserItemDataDto.self, await bridge.handle(request("POST", "/UserPlayedItems/plex-503")))
        #expect(played.isPlayed == true)
        let sent = await plex.lastRequest(path: "/:/scrobble")
        #expect(queryValue(sent, "key") == "503")
        #expect(queryValue(sent, "identifier") == "com.plexapp.plugins.library")

        _ = await bridge.handle(request("DELETE", "/UserPlayedItems/plex-503"))
        #expect(queryValue(await plex.lastRequest(path: "/:/unscrobble"), "key") == "503")
    }

    @Test
    func nextUpForShowUsesAllEpisodes() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/metadata/501/allLeaves", fixture: "show_leaves")

        let result = try decode(BaseItemDtoQueryResult.self, await PlexBridge.fake(plex).handle(request("/Shows/NextUp?seriesId=plex-501")))
        #expect(result.items?.map(\.id) == ["plex-513"])
    }

    @Test
    func episodesOfOneSeasonNumber() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/metadata/501/allLeaves", fixture: "show_leaves")

        let result = try decode(BaseItemDtoQueryResult.self, await PlexBridge.fake(plex).handle(request("/Shows/plex-501/Episodes?season=1")))
        #expect(result.items?.map(\.id) == ["plex-511", "plex-512", "plex-513"])
    }

    @Test
    func unknownEndpointsAreNotFoundAndPlexErrorsPassThrough() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/sections", status: 401)
        let bridge = PlexBridge.fake(plex)

        #expect(await bridge.handle(request("POST", "/Library/Refresh")).statusCode == 404)
        #expect(await bridge.handle(request("/UserViews")).statusCode == 401)
        #expect(await bridge.handle(request("/Persons")).statusCode == 200)
    }

    @Test
    func startingServerIsAskedAgain() async throws {
        let plex = FakePlex()
        await plex.answer("GET pms/library/sections", status: 503, body: "")
        let bridge = PlexBridge.fake(plex)

        let response = await bridge.handle(request("/UserViews"))
        #expect(response.statusCode == 503)
        #expect(await plex.requests.count == 2)
    }
}
