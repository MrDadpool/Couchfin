//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import Foundation
import JellyfinAPI

/// Builds the authenticated requests for a download: the media file, text subtitle sidecars and artwork.
enum DownloadRequests {

    /// Transcoded downloads: one stereo AAC track at this bitrate.
    static let transcodedAudioBitrate = 192_000

    struct Server {

        let url: URL
        let accessToken: String
        let deviceID: String
    }

    static func media(
        itemID: String,
        mediaSource: MediaSourceInfo,
        quality: DownloadQuality,
        audioStreamIndex: Int?,
        server: Server,
        allowCellular: Bool
    ) -> URLRequest? {
        let url: URL?

        switch quality {
        case .original:
            // A version of a multi-version item is its own item, so download the chosen source by its ID.
            url = endpoint(server.url, path: "/Items/\(mediaSource.id ?? itemID)/Download", query: [])
        case let .transcoded(bitrate):
            var query: [URLQueryItem] = [
                .init(name: "static", value: "false"),
                .init(name: "container", value: "mp4"),
                .init(name: "videoCodec", value: "h264"),
                .init(name: "audioCodec", value: "aac"),
                .init(name: "videoBitRate", value: String(max(bitrate - transcodedAudioBitrate, 500_000))),
                .init(name: "audioBitRate", value: String(transcodedAudioBitrate)),
                .init(name: "maxAudioChannels", value: "2"),
                .init(name: "deviceId", value: server.deviceID),
                .init(name: "playSessionId", value: UUID().uuidString),
            ]

            if let mediaSourceID = mediaSource.id {
                query.append(.init(name: "mediaSourceId", value: mediaSourceID))
            }

            if let audioStreamIndex {
                query.append(.init(name: "audioStreamIndex", value: String(audioStreamIndex)))
            }

            url = endpoint(server.url, path: "/Videos/\(itemID)/stream.mp4", query: query)
        }

        guard let url else { return nil }

        var request = authorized(URLRequest(url: url), server: server)
        request.allowsExpensiveNetworkAccess = allowCellular
        request.allowsCellularAccess = allowCellular
        request.allowsConstrainedNetworkAccess = false
        return request
    }

    /// Text subtitles to save beside the media file. An original file already carries its embedded
    /// tracks, so it only needs external ones; a transcoded MP4 loses them all, so it gets every text track.
    static func sidecarStreams(in mediaSource: MediaSourceInfo, quality: DownloadQuality) -> [MediaStream] {
        (mediaSource.mediaStreams ?? []).filter { stream in
            guard stream.type == .subtitle, stream.isTextSubtitleStream == true, stream.index != nil else { return false }

            switch quality {
            case .original:
                return stream.isExternal == true
            case .transcoded:
                return true
            }
        }
    }

    /// Keeps ASS/SSA styling (mpv renders it); everything else becomes SRT.
    static func sidecarFormat(for stream: MediaStream) -> String {
        switch stream.codec?.lowercased() {
        case "ass": "ass"
        case "ssa": "ssa"
        default: "srt"
        }
    }

    static func subtitle(
        itemID: String,
        mediaSourceID: String,
        stream: MediaStream,
        server: Server
    ) -> URLRequest? {
        guard let index = stream.index else { return nil }

        let path = "/Videos/\(itemID)/\(mediaSourceID)/Subtitles/\(index)/Stream.\(sidecarFormat(for: stream))"
        return endpoint(server.url, path: path, query: []).map { authorized(URLRequest(url: $0), server: server) }
    }

    static func image(itemID: String, server: Server) -> URLRequest? {
        let query: [URLQueryItem] = [
            .init(name: "maxWidth", value: "600"),
            .init(name: "quality", value: "90"),
        ]

        return endpoint(server.url, path: "/Items/\(itemID)/Images/Primary", query: query)
            .map { authorized(URLRequest(url: $0), server: server) }
    }

    private static func endpoint(_ base: URL, path: String, query: [URLQueryItem]) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }

        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }

    private static func authorized(_ request: URLRequest, server: Server) -> URLRequest {
        var request = request
        // X-Emby-Token is ignored when the server disables legacy authorization.
        request.setValue("MediaBrowser Token=\"\(server.accessToken)\"", forHTTPHeaderField: "Authorization")
        return request
    }
}
