//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

/// Answers the Jellyfin requests the app makes, using a Plex Media Server.
///
/// The app talks to a Plex server through an ordinary `JellyfinClient` whose session routes every request here
/// (`PlexBridgeURLProtocol`). The request's address is the Plex server; its `Authorization: MediaBrowser …` header
/// carries the Plex token and the device ID, which becomes Plex's client identifier.
///
/// ```
/// view model ─▶ JellyfinClient ─▶ URLSession ─▶ PlexBridgeURLProtocol ─▶ PlexBridge.handle
///                                                                        │  Jellyfin path → Plex calls
///                                                     Plex Media Server ◀┘  Plex JSON → Jellyfin DTOs
/// ```
public final class PlexBridge: Sendable {

    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public static let shared = PlexBridge()

    public static let productName = "Plex Media Server"

    let transport: Transport
    let accountURL: URL
    let clientsURL: URL
    let state = PlexBridgeState()

    public init(
        accountURL: URL = URL(string: "https://plex.tv")!,
        clientsURL: URL = URL(string: "https://clients.plex.tv")!,
        transport: Transport? = nil
    ) {
        self.accountURL = accountURL
        self.clientsURL = clientsURL
        self.transport = transport ?? Self.urlSessionTransport
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static let urlSessionTransport: Transport = { request in
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PlexError.badResponse }

        return (data, http)
    }

    // MARK: Handling

    public func handle(_ request: PlexBridgeRequest) async -> PlexBridgeResponse {
        let context = Context(request: request)

        do {
            return try await route(request, context: context)
        } catch let error as PlexError {
            return error.response
        } catch is CancellationError {
            return .status(499)
        } catch {
            return .message(502, error.localizedDescription)
        }
    }

    private func route(_ request: PlexBridgeRequest, context: Context) async throws -> PlexBridgeResponse {
        let segments = request.url.path.split(separator: "/").map(String.init)
        let lower = segments.map { $0.lowercased() }
        let query = PlexQuery(url: request.url)
        let method = request.method.uppercased()

        switch (method, lower.joined(separator: "/")) {
        // Server and sign-in
        case ("GET", P("system/info/public")), ("GET", P("system/info")):
            return try await .json(publicInfo(context: context))

        case (_, P("system/ping")):
            return .json(Self.productName)

        case ("GET", P("users/public")):
            return .rawJSON("[]")

        case ("GET", P("branding/configuration")):
            return .json(BrandingOptionsDto(customCss: nil, isSplashscreenEnabled: false, loginDisclaimer: nil))

        case ("GET", P("quickconnect/enabled")):
            return .json(true)

        case ("POST", P("quickconnect/initiate")):
            return try await .json(initiatePin(context: context))

        case ("GET", P("quickconnect/connect")):
            return try await .json(checkPin(secret: query.value("secret"), context: context))

        case ("POST", P("users/authenticatewithquickconnect")):
            let body = try decodeBody(QuickConnectDto.self, request)
            return try await .json(authenticate(pinSecret: body.secret, context: context))

        case ("POST", P("users/authenticatebyname")):
            let body = try decodeBody(AuthenticateUserByName.self, request)
            return try await .json(authenticate(username: body.username ?? "", password: body.pw ?? "", context: context))

        case ("GET", P("users/me")):
            return try await .json(user(id: nil, context: context))

        case ("GET", P("users")):
            return try await .json([user(id: nil, context: context)])

        case ("GET", P("users/*")):
            return try await .json(user(id: segments[1], context: context))

        case (_, P("sessions/logout")), (_, P("sessions/capabilities")), (_, P("sessions/capabilities/full")):
            return .noContent

        // Libraries and items
        case ("GET", P("userviews")), ("GET", P("library/mediafolders")):
            return try await .json(views(context: context))

        case ("GET", P("items")):
            return try await .json(items(ItemsQuery(query), context: context))

        case ("GET", P("items/latest")):
            return try await .json(latest(ItemsQuery(query), context: context))

        case ("GET", P("items/filters")):
            return .json(QueryFiltersLegacy(genres: [], officialRatings: [], tags: [], years: []))

        case ("GET", P("items/filters2")):
            return .json(QueryFilters(audioLanguages: [], genres: [], subtitleLanguages: [], tags: []))

        case ("GET", P("items/*")):
            return try await .json(item(id: segments[1], context: context))

        case ("GET", P("items/*/similar")):
            return try await .json(similar(id: segments[1], limit: query.int("limit"), context: context))

        case ("GET", P("items/*/localtrailers")), ("GET", P("items/*/specialfeatures")),
             ("GET", P("items/*/images")), ("GET", P("items/*/thememedia")):
            return .rawJSON("[]")

        case ("GET", P("items/*/playbackinfo")), ("POST", P("items/*/playbackinfo")):
            return try await .json(playbackInfo(id: segments[1], context: context))

        case ("GET", P("useritems/resume")):
            return try await .json(resume(ItemsQuery(query), context: context))

        case ("GET", P("useritems/*/userdata")):
            return try await .json(userData(id: segments[1], context: context))

        case ("POST", P("useritems/*/userdata")):
            let body = try decodeBody(UpdateUserItemDataDto.self, request)
            return try await .json(updateUserData(id: segments[1], body, context: context))

        case ("POST", P("userplayeditems/*")):
            return try await .json(setPlayed(id: segments[1], played: true, context: context))

        case ("DELETE", P("userplayeditems/*")):
            return try await .json(setPlayed(id: segments[1], played: false, context: context))

        case (_, P("userfavoriteitems/*")):
            // Plex has no favorites; answer with the item's unchanged user data.
            return try await .json(userData(id: segments[1], context: context))

        case ("GET", P("shows/nextup")):
            return try await .json(nextUp(ItemsQuery(query), context: context))

        case ("GET", P("shows/*/seasons")):
            return try await .json(seasons(seriesID: segments[1], context: context))

        case ("GET", P("shows/*/episodes")):
            return try await .json(episodes(seriesID: segments[1], query: ItemsQuery(query), context: context))

        case ("GET", P("genres")):
            return try await .json(genres(ItemsQuery(query), context: context))

        // Playback reports
        case ("POST", P("sessions/playing")):
            let body = try decodeBody(PlaybackStateInfo.self, request)
            try await timeline(
                itemID: body.itemID,
                positionTicks: body.positionTicks,
                state: body.isPaused == true ? "paused" : "playing",
                context: context
            )
            return .noContent

        case ("POST", P("sessions/playing/progress")):
            let body = try decodeBody(PlaybackStateInfo.self, request)
            try await timeline(
                itemID: body.itemID,
                positionTicks: body.positionTicks,
                state: body.isPaused == true ? "paused" : "playing",
                context: context
            )
            return .noContent

        case ("POST", P("sessions/playing/stopped")):
            let body = try decodeBody(PlaybackStopInfo.self, request)
            try await timeline(itemID: body.itemID, positionTicks: body.positionTicks, state: "stopped", context: context)
            return .noContent

        case (_, P("sessions/playing/ping")):
            return .noContent

        case ("GET", P("playback/bitratetest")):
            let size = min(max(query.int("size") ?? 0, 0), 1_000_000)
            return PlexBridgeResponse(statusCode: 200, headers: ["Content-Type": "application/octet-stream"], body: Data(count: size))

        // Jellyfin features Plex does not have: empty answers keep the screens quiet.
        case ("GET", P("persons")), ("GET", P("studios")), ("GET", P("artists")), ("GET", P("artists/albumartists")),
             ("GET", P("mediasegments/*")), ("GET", P("videos/*/additionalparts")), ("GET", P("livetv/*")),
             ("GET", P("livetv/*/*")):
            return .rawJSON(Self.emptyQueryResult)

        case ("GET", P("search/hints")):
            return .rawJSON(#"{"SearchHints":[],"TotalRecordCount":0}"#)

        case ("GET", P("displaypreferences/*")):
            return .json(DisplayPreferencesDto(id: segments[1]))

        case ("POST", P("displaypreferences/*")):
            return .noContent

        case ("GET", P("plugins")), ("GET", P("sessions")), ("GET", P("devices")):
            return .rawJSON("[]")

        default:
            return .message(404, "Not available on Plex: \(method) \(request.url.path)")
        }
    }

    static let emptyQueryResult = #"{"Items":[],"TotalRecordCount":0,"StartIndex":0}"#

    // MARK: Plex requests

    /// A request to the Plex server the app addressed.
    func pms<T: Decodable & Sendable>(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        context: Context,
        authenticated: Bool = true,
        as type: T.Type = PlexResponse<PlexMediaContainer>.self
    ) async throws -> T {
        let data = try await pmsData(path, query: query, method: method, context: context, authenticated: authenticated)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw PlexError.badResponse
        }
    }

    func pmsData(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        context: Context,
        authenticated: Bool = true
    ) async throws -> Data {
        guard var components = URLComponents(url: context.server, resolvingAgainstBaseURL: false) else {
            throw PlexError.badResponse
        }

        components.path = path
        components.queryItems = query.isEmpty ? nil : query

        guard let url = components.url else { throw PlexError.badResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method
        context.plexHeaders(includeToken: authenticated).forEach { request.setValue($1, forHTTPHeaderField: $0) }

        return try await send(request, retryWhileStarting: true)
    }

    /// A request to plex.tv (account, PIN, servers).
    func account<T: Decodable & Sendable>(
        _ base: URL,
        path: String,
        method: String = "GET",
        form: [URLQueryItem] = [],
        token: String?,
        context: Context
    ) async throws -> T {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.path = path

        if method == "GET", form.isNotEmpty {
            components.queryItems = form
        }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        context.plexHeaders(includeToken: false).forEach { request.setValue($1, forHTTPHeaderField: $0) }

        if let token {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }

        if method != "GET" {
            var body = URLComponents()
            body.queryItems = form
            request.httpBody = Data((body.percentEncodedQuery ?? "").utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }

        let data = try await send(request, retryWhileStarting: false)

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw PlexError.badResponse
        }
    }

    private func send(_ request: URLRequest, retryWhileStarting: Bool) async throws -> Data {
        let (data, response) = try await transport(request)

        // Plex answers 503 with Retry-After while the server is starting.
        if response.statusCode == 503, retryWhileStarting {
            let seconds = min(Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 2, 5)
            try await Task.sleep(for: .seconds(seconds))
            return try await send(request, retryWhileStarting: false)
        }

        guard (200 ..< 300).contains(response.statusCode) else {
            throw PlexError.status(response.statusCode)
        }

        return data
    }

    // MARK: Bodies

    func decodeBody<T: Decodable>(_ type: T.Type, _ request: PlexBridgeRequest) throws -> T {
        guard let body = request.body, body.isNotEmpty else { throw PlexError.status(400) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(string, strategy: .iso8601) {
                return date
            }
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) {
                return date
            }
            return Date()
        }

        do {
            return try decoder.decode(T.self, from: body)
        } catch {
            throw PlexError.status(400)
        }
    }
}

// MARK: - Request, response, context

public struct PlexBridgeRequest: Sendable {

    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?

    public init(method: String, url: URL, headers: [String: String], body: Data?) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

public struct PlexBridgeResponse: Sendable {

    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static func json(_ value: some Encodable) -> PlexBridgeResponse {
        do {
            return try PlexBridgeResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: encoder.encode(value))
        } catch {
            return .message(500, "Could not encode the Plex answer")
        }
    }

    static func rawJSON(_ string: String) -> PlexBridgeResponse {
        PlexBridgeResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: Data(string.utf8))
    }

    static func message(_ status: Int, _ message: String) -> PlexBridgeResponse {
        PlexBridgeResponse(statusCode: status, headers: ["Content-Type": "text/plain"], body: Data(message.utf8))
    }

    static func status(_ status: Int) -> PlexBridgeResponse {
        PlexBridgeResponse(statusCode: status, headers: [:], body: Data())
    }

    static let noContent = PlexBridgeResponse(statusCode: 204, headers: [:], body: Data())
}

public enum PlexError: Error, Equatable, Sendable {

    case status(Int)
    case badResponse
    case serverNotOnAccount
    case addressNotListed
    case notSignedIn

    var response: PlexBridgeResponse {
        switch self {
        case let .status(code):
            .message(code, "Plex answered \(code)")

        case .badResponse:
            .message(502, "Plex sent an answer Couchfin could not read")

        case .serverNotOnAccount:
            .message(401, "This Plex account cannot use this server")

        case .addressNotListed:
            .message(
                401,
                "Plex does not list this address for the server. Use its home network address, or add this one in Plex under Settings > Network > Custom server access URLs"
            )

        case .notSignedIn:
            .message(401, "Sign in to Plex first")
        }
    }
}

/// What every request carries: which server, which token, which device.
struct Context: Sendable {

    let server: URL
    let token: String?
    let clientIdentifier: String
    let deviceName: String
    let version: String

    init(request: PlexBridgeRequest) {
        var components = URLComponents(url: request.url, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.path = ""
        components.query = nil
        components.fragment = nil
        server = components.url ?? request.url

        let fields = Self.authorizationFields(
            request.headers.first { $0.key.lowercased() == "authorization" }?.value ?? ""
        )
        token = fields["Token"].flatMap { $0.isEmpty ? nil : $0 }
            ?? request.headers.first { $0.key.lowercased() == "x-emby-token" }?.value
        clientIdentifier = fields["DeviceId"] ?? "couchfin"
        deviceName = fields["Device"] ?? "Couchfin"
        version = fields["Version"] ?? "1.0"
    }

    /// `MediaBrowser DeviceId=…, Device=…, Client=…, Version=…, Token=…` (values may be quoted).
    static func authorizationFields(_ header: String) -> [String: String] {
        var string = header
        if let space = string.firstIndex(of: " "), string.hasPrefix("MediaBrowser") || string.hasPrefix("Emby") {
            string = String(string[string.index(after: space)...])
        }

        var fields: [String: String] = [:]
        for pair in string.components(separatedBy: ", ") {
            guard let equals = pair.firstIndex(of: "=") else { continue }

            let key = pair[..<equals].trimmingCharacters(in: .whitespaces)
            let value = pair[pair.index(after: equals)...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            fields[key] = value
        }

        return fields
    }

    func plexHeaders(includeToken: Bool) -> [String: String] {
        var headers = [
            "Accept": "application/json",
            "X-Plex-Product": "Couchfin",
            "X-Plex-Version": version,
            "X-Plex-Client-Identifier": clientIdentifier,
            "X-Plex-Device-Name": deviceName,
            "X-Plex-Device": deviceName,
            "X-Plex-Platform": Self.platform,
        ]

        if includeToken, let token {
            headers["X-Plex-Token"] = token
        }

        return headers
    }

    static var platform: String {
        #if os(tvOS)
        "tvOS"
        #elseif os(macOS)
        "macOS"
        #else
        "iOS"
        #endif
    }
}

/// Query items of a Jellyfin request. The SDK repeats a key for each array element; some callers join with commas.
struct PlexQuery: Sendable {

    let items: [URLQueryItem]

    init(url: URL) {
        items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    func values(_ name: String) -> [String] {
        items
            .filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            .compactMap(\.value)
            .flatMap { $0.split(separator: ",").map(String.init) }
            .filter(\.isNotEmpty)
    }

    func value(_ name: String) -> String? {
        values(name).first
    }

    func int(_ name: String) -> Int? {
        value(name).flatMap(Int.init)
    }

    func bool(_ name: String) -> Bool? {
        value(name).map { $0.lowercased() == "true" || $0 == "1" }
    }
}

/// Small caches shared by all requests: sign-in PINs, account names, item durations for progress reports.
actor PlexBridgeState {

    private var pinTokens: [Int: String] = [:]
    private var accounts: [String: PlexAccount] = [:]
    private var durations: [String: Int] = [:]

    func setPinToken(_ token: String, for pin: Int) {
        pinTokens[pin] = token
    }

    func takePinToken(_ pin: Int) -> String? {
        pinTokens.removeValue(forKey: pin)
    }

    func account(for token: String) -> PlexAccount? {
        accounts[token]
    }

    func setAccount(_ account: PlexAccount, for token: String) {
        accounts[token] = account
    }

    func duration(_ key: String) -> Int? {
        durations[key]
    }

    func setDuration(_ duration: Int, for key: String) {
        if durations.count > 500 {
            durations.removeAll()
        }
        durations[key] = duration
    }
}

/// A route pattern: path segments separated by `/`, `*` matching any one segment.
struct P {

    let segments: [Substring]

    init(_ pattern: String) {
        segments = pattern.split(separator: "/")
    }

    static func ~= (pattern: P, path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.count == pattern.segments.count else { return false }

        return zip(pattern.segments, parts).allSatisfy { $0 == "*" || $0 == $1 }
    }
}
