//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// Plex Media Server and plex.tv JSON (requested with `Accept: application/json`).
// Plex sends some numbers as strings and some flags as 0/1, so the fields decode leniently.

public struct PlexResponse<Container: Decodable & Sendable>: Decodable, Sendable {

    public let mediaContainer: Container

    enum CodingKeys: String, CodingKey {

        case mediaContainer = "MediaContainer"
    }
}

public struct PlexMediaContainer: Decodable, Sendable {

    public var size: Int?
    public var totalSize: Int?
    public var offset: Int?
    public var machineIdentifier: String?
    public var friendlyName: String?
    public var version: String?
    public var librarySectionID: String?
    public var librarySectionTitle: String?
    public var metadata: [PlexMetadata]
    public var directory: [PlexDirectory]
    public var hub: [PlexHub]

    enum CodingKeys: String, CodingKey {

        case size
        case totalSize
        case offset
        case machineIdentifier
        case friendlyName
        case version
        case librarySectionID
        case librarySectionTitle
        case metadata = "Metadata"
        case directory = "Directory"
        case hub = "Hub"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        size = values.lossyInt(.size)
        totalSize = values.lossyInt(.totalSize)
        offset = values.lossyInt(.offset)
        machineIdentifier = values.lossyString(.machineIdentifier)
        friendlyName = values.lossyString(.friendlyName)
        version = values.lossyString(.version)
        librarySectionID = values.lossyString(.librarySectionID)
        librarySectionTitle = values.lossyString(.librarySectionTitle)
        metadata = (try? values.decodeIfPresent([PlexMetadata].self, forKey: .metadata)) ?? []
        directory = (try? values.decodeIfPresent([PlexDirectory].self, forKey: .directory)) ?? []
        hub = (try? values.decodeIfPresent([PlexHub].self, forKey: .hub)) ?? []
    }
}

public struct PlexHub: Decodable, Sendable {

    public var hubIdentifier: String?
    public var type: String?
    public var title: String?
    public var metadata: [PlexMetadata]

    enum CodingKeys: String, CodingKey {

        case hubIdentifier
        case type
        case title
        case metadata = "Metadata"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hubIdentifier = values.lossyString(.hubIdentifier)
        type = values.lossyString(.type)
        title = values.lossyString(.title)
        metadata = (try? values.decodeIfPresent([PlexMetadata].self, forKey: .metadata)) ?? []
    }
}

/// A library section (`/library/sections`) or a tag entry such as a genre (`/library/sections/{id}/genre`).
public struct PlexDirectory: Decodable, Sendable {

    public var key: String?
    public var type: String?
    public var title: String?
    public var thumb: String?
    public var art: String?
    public var agent: String?
    public var language: String?
    public var updatedAt: Int?

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = values.lossyString(.key)
        type = values.lossyString(.type)
        title = values.lossyString(.title)
        thumb = values.lossyString(.thumb)
        art = values.lossyString(.art)
        agent = values.lossyString(.agent)
        language = values.lossyString(.language)
        updatedAt = values.lossyInt(.updatedAt)
    }

    enum CodingKeys: String, CodingKey {

        case key
        case type
        case title
        case thumb
        case art
        case agent
        case language
        case updatedAt
    }
}

public struct PlexTag: Decodable, Sendable {

    public var id: String?
    public var tag: String?
    public var role: String?
    public var thumb: String?

    enum CodingKeys: String, CodingKey {

        case id
        case tag
        case role
        case thumb
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = values.lossyString(.id)
        tag = values.lossyString(.tag)
        role = values.lossyString(.role)
        thumb = values.lossyString(.thumb)
    }
}

public struct PlexImage: Decodable, Sendable {

    public var type: String?
    public var url: String?
}

public struct PlexChapter: Decodable, Sendable {

    public var tag: String?
    public var index: Int?
    public var startTimeOffset: Int?

    enum CodingKeys: String, CodingKey {

        case tag
        case index
        case startTimeOffset
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tag = values.lossyString(.tag)
        index = values.lossyInt(.index)
        startTimeOffset = values.lossyInt(.startTimeOffset)
    }
}

public struct PlexMetadata: Decodable, Sendable {

    public var ratingKey: String?
    public var key: String?
    public var guid: String?
    public var type: String?
    public var title: String?
    public var titleSort: String?
    public var originalTitle: String?
    public var summary: String?
    public var tagline: String?
    public var year: Int?
    public var index: Int?
    public var parentIndex: Int?
    public var thumb: String?
    public var art: String?
    public var parentThumb: String?
    public var grandparentThumb: String?
    public var grandparentArt: String?
    public var duration: Int?
    public var viewOffset: Int?
    public var viewCount: Int?
    public var lastViewedAt: Int?
    public var addedAt: Int?
    public var originallyAvailableAt: String?
    public var contentRating: String?
    public var rating: Double?
    public var audienceRating: Double?
    public var studio: String?
    public var leafCount: Int?
    public var viewedLeafCount: Int?
    public var childCount: Int?
    public var parentRatingKey: String?
    public var parentTitle: String?
    public var grandparentRatingKey: String?
    public var grandparentTitle: String?
    public var librarySectionID: String?
    public var librarySectionTitle: String?
    public var genre: [PlexTag]
    public var director: [PlexTag]
    public var writer: [PlexTag]
    public var role: [PlexTag]
    public var image: [PlexImage]
    public var chapter: [PlexChapter]
    public var media: [PlexMedia]

    enum CodingKeys: String, CodingKey {

        case ratingKey
        case key
        case guid
        case type
        case title
        case titleSort
        case originalTitle
        case summary
        case tagline
        case year
        case index
        case parentIndex
        case thumb
        case art
        case parentThumb
        case grandparentThumb
        case grandparentArt
        case duration
        case viewOffset
        case viewCount
        case lastViewedAt
        case addedAt
        case originallyAvailableAt
        case contentRating
        case rating
        case audienceRating
        case studio
        case leafCount
        case viewedLeafCount
        case childCount
        case parentRatingKey
        case parentTitle
        case grandparentRatingKey
        case grandparentTitle
        case librarySectionID
        case librarySectionTitle
        case genre = "Genre"
        case director = "Director"
        case writer = "Writer"
        case role = "Role"
        case image = "Image"
        case chapter = "Chapter"
        case media = "Media"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ratingKey = values.lossyString(.ratingKey)
        key = values.lossyString(.key)
        guid = values.lossyString(.guid)
        type = values.lossyString(.type)
        title = values.lossyString(.title)
        titleSort = values.lossyString(.titleSort)
        originalTitle = values.lossyString(.originalTitle)
        summary = values.lossyString(.summary)
        tagline = values.lossyString(.tagline)
        year = values.lossyInt(.year)
        index = values.lossyInt(.index)
        parentIndex = values.lossyInt(.parentIndex)
        thumb = values.lossyString(.thumb)
        art = values.lossyString(.art)
        parentThumb = values.lossyString(.parentThumb)
        grandparentThumb = values.lossyString(.grandparentThumb)
        grandparentArt = values.lossyString(.grandparentArt)
        duration = values.lossyInt(.duration)
        viewOffset = values.lossyInt(.viewOffset)
        viewCount = values.lossyInt(.viewCount)
        lastViewedAt = values.lossyInt(.lastViewedAt)
        addedAt = values.lossyInt(.addedAt)
        originallyAvailableAt = values.lossyString(.originallyAvailableAt)
        contentRating = values.lossyString(.contentRating)
        rating = values.lossyDouble(.rating)
        audienceRating = values.lossyDouble(.audienceRating)
        studio = values.lossyString(.studio)
        leafCount = values.lossyInt(.leafCount)
        viewedLeafCount = values.lossyInt(.viewedLeafCount)
        childCount = values.lossyInt(.childCount)
        parentRatingKey = values.lossyString(.parentRatingKey)
        parentTitle = values.lossyString(.parentTitle)
        grandparentRatingKey = values.lossyString(.grandparentRatingKey)
        grandparentTitle = values.lossyString(.grandparentTitle)
        librarySectionID = values.lossyString(.librarySectionID)
        librarySectionTitle = values.lossyString(.librarySectionTitle)
        genre = (try? values.decodeIfPresent([PlexTag].self, forKey: .genre)) ?? []
        director = (try? values.decodeIfPresent([PlexTag].self, forKey: .director)) ?? []
        writer = (try? values.decodeIfPresent([PlexTag].self, forKey: .writer)) ?? []
        role = (try? values.decodeIfPresent([PlexTag].self, forKey: .role)) ?? []
        image = (try? values.decodeIfPresent([PlexImage].self, forKey: .image)) ?? []
        chapter = (try? values.decodeIfPresent([PlexChapter].self, forKey: .chapter)) ?? []
        media = (try? values.decodeIfPresent([PlexMedia].self, forKey: .media)) ?? []
    }
}

public struct PlexMedia: Decodable, Sendable {

    public var id: String?
    public var duration: Int?
    public var bitrate: Int?
    public var width: Int?
    public var height: Int?
    public var container: String?
    public var videoCodec: String?
    public var audioCodec: String?
    public var videoResolution: String?
    public var part: [PlexPart]

    enum CodingKeys: String, CodingKey {

        case id
        case duration
        case bitrate
        case width
        case height
        case container
        case videoCodec
        case audioCodec
        case videoResolution
        case part = "Part"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = values.lossyString(.id)
        duration = values.lossyInt(.duration)
        bitrate = values.lossyInt(.bitrate)
        width = values.lossyInt(.width)
        height = values.lossyInt(.height)
        container = values.lossyString(.container)
        videoCodec = values.lossyString(.videoCodec)
        audioCodec = values.lossyString(.audioCodec)
        videoResolution = values.lossyString(.videoResolution)
        part = (try? values.decodeIfPresent([PlexPart].self, forKey: .part)) ?? []
    }
}

public struct PlexPart: Decodable, Sendable {

    public var id: String?
    public var key: String?
    public var duration: Int?
    public var file: String?
    public var size: Int?
    public var container: String?
    public var stream: [PlexStream]

    enum CodingKeys: String, CodingKey {

        case id
        case key
        case duration
        case file
        case size
        case container
        case stream = "Stream"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = values.lossyString(.id)
        key = values.lossyString(.key)
        duration = values.lossyInt(.duration)
        file = values.lossyString(.file)
        size = values.lossyInt(.size)
        container = values.lossyString(.container)
        stream = (try? values.decodeIfPresent([PlexStream].self, forKey: .stream)) ?? []
    }
}

public struct PlexStream: Decodable, Sendable {

    /// 1 video, 2 audio, 3 subtitle.
    public var streamType: Int?
    public var id: String?
    public var index: Int?
    public var key: String?
    public var codec: String?
    public var language: String?
    public var languageCode: String?
    public var languageTag: String?
    public var title: String?
    public var displayTitle: String?
    public var extendedDisplayTitle: String?
    public var isDefault: Bool?
    public var isForced: Bool?
    public var isHearingImpaired: Bool?
    public var isSelected: Bool?
    public var channels: Int?
    public var audioChannelLayout: String?
    public var bitrate: Int?
    public var samplingRate: Int?
    public var width: Int?
    public var height: Int?
    public var frameRate: Double?
    public var profile: String?
    public var bitDepth: Int?
    public var colorTrc: String?
    public var colorPrimaries: String?
    public var colorSpace: String?
    public var format: String?

    enum CodingKeys: String, CodingKey {

        case streamType
        case id
        case index
        case key
        case codec
        case language
        case languageCode
        case languageTag
        case title
        case displayTitle
        case extendedDisplayTitle
        case channels
        case audioChannelLayout
        case bitrate
        case samplingRate
        case width
        case height
        case frameRate
        case profile
        case bitDepth
        case colorTrc
        case colorPrimaries
        case colorSpace
        case format
        case isDefault = "default"
        case isForced = "forced"
        case isHearingImpaired = "hearingImpaired"
        case isSelected = "selected"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        streamType = values.lossyInt(.streamType)
        id = values.lossyString(.id)
        index = values.lossyInt(.index)
        key = values.lossyString(.key)
        codec = values.lossyString(.codec)
        language = values.lossyString(.language)
        languageCode = values.lossyString(.languageCode)
        languageTag = values.lossyString(.languageTag)
        title = values.lossyString(.title)
        displayTitle = values.lossyString(.displayTitle)
        extendedDisplayTitle = values.lossyString(.extendedDisplayTitle)
        isDefault = values.lossyBool(.isDefault)
        isForced = values.lossyBool(.isForced)
        isHearingImpaired = values.lossyBool(.isHearingImpaired)
        isSelected = values.lossyBool(.isSelected)
        channels = values.lossyInt(.channels)
        audioChannelLayout = values.lossyString(.audioChannelLayout)
        bitrate = values.lossyInt(.bitrate)
        samplingRate = values.lossyInt(.samplingRate)
        width = values.lossyInt(.width)
        height = values.lossyInt(.height)
        frameRate = values.lossyDouble(.frameRate)
        profile = values.lossyString(.profile)
        bitDepth = values.lossyInt(.bitDepth)
        colorTrc = values.lossyString(.colorTrc)
        colorPrimaries = values.lossyString(.colorPrimaries)
        colorSpace = values.lossyString(.colorSpace)
        format = values.lossyString(.format)
    }
}

// MARK: - plex.tv

public struct PlexPin: Decodable, Sendable {

    public var id: Int
    public var code: String
    public var authToken: String?
}

public struct PlexAccount: Decodable, Sendable {

    public var id: Int?
    public var uuid: String?
    public var username: String?
    public var title: String?
    public var email: String?
    public var thumb: String?
    public var authToken: String?
}

public struct PlexResource: Decodable, Sendable {

    public var name: String?
    public var clientIdentifier: String?
    public var provides: String?
    public var owned: Bool?
    public var accessToken: String?
    public var connections: [PlexConnection]

    enum CodingKeys: String, CodingKey {

        case name
        case clientIdentifier
        case provides
        case owned
        case accessToken
        case connections
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = values.lossyString(.name)
        clientIdentifier = values.lossyString(.clientIdentifier)
        provides = values.lossyString(.provides)
        owned = values.lossyBool(.owned)
        accessToken = values.lossyString(.accessToken)
        connections = (try? values.decodeIfPresent([PlexConnection].self, forKey: .connections)) ?? []
    }

    public var isServer: Bool {
        provides?.split(separator: ",").contains("server") == true
    }

    /// Whether plex.tv lists `url` as one of this server's addresses (its LAN address, plex.direct names,
    /// or a custom server access URL), compared by host and port.
    public func lists(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }

        let port = url.port ?? PlexConnection.defaultPort(scheme: url.scheme)

        return connections.contains { connection in
            let uri = connection.uri.flatMap(URL.init(string:))
            let uriPort: Int? = uri.flatMap { $0.port ?? PlexConnection.defaultPort(scheme: $0.scheme) }

            if let port, uri?.host()?.lowercased() == host, uriPort == port {
                return true
            }
            guard let port else { return false }

            return connection.address?.lowercased() == host && (connection.port ?? uriPort) == port
        }
    }
}

public struct PlexConnection: Decodable, Sendable {

    public var uri: String?
    public var address: String?
    public var port: Int?
    public var isLocal: Bool?
    public var isRelay: Bool?

    enum CodingKeys: String, CodingKey {

        case uri
        case address
        case port
        case isLocal = "local"
        case isRelay = "relay"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        uri = values.lossyString(.uri)
        address = values.lossyString(.address)
        port = values.lossyInt(.port)
        isLocal = values.lossyBool(.isLocal)
        isRelay = values.lossyBool(.isRelay)
    }

    static func defaultPort(scheme: String?) -> Int? {
        switch scheme?.lowercased() {
        case "http": 80
        case "https": 443
        default: nil
        }
    }
}

// MARK: - Lenient decoding

extension KeyedDecodingContainer {

    func lossyString(_ key: Key) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return String(value)
        }
        return nil
    }

    func lossyInt(_ key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return Int(value)
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return Int(value)
        }
        return nil
    }

    func lossyDouble(_ key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return Double(value)
        }
        return nil
    }

    func lossyBool(_ key: Key) -> Bool? {
        if let value = try? decodeIfPresent(Bool.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return value != 0
        }
        if let value = try? decodeIfPresent(String.self, forKey: key) {
            return value == "1" || value.lowercased() == "true"
        }
        return nil
    }
}
