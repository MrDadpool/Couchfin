//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

extension PlexBridge {

    /// Every Plex version of the item, playing the original file directly (mpv plays any container).
    /// The stream address is a server path with the token, which the app joins to the server address.
    func playbackInfo(id: String, context: Context) async throws -> PlaybackInfoResponse {
        guard let key = PlexID.ratingKey(id), let metadata = try await metadata(key, context: context) else {
            throw PlexError.status(404)
        }

        guard let token = context.token else { throw PlexError.notSignedIn }

        let sources = metadata.media.map { PlexMapper.mediaSource($0, metadata: metadata, token: token) }
        guard sources.isNotEmpty else { throw PlexError.status(404) }

        return PlaybackInfoResponse(mediaSources: sources, playSessionID: UUID().uuidString)
    }

    /// Jellyfin start/progress/stop reports become Plex timeline updates. Plex marks an item watched by
    /// itself near the end, as it does for its own apps.
    func timeline(itemID: String?, positionTicks: Int?, state: String, context: Context) async throws {
        guard let key = PlexID.ratingKey(itemID) else { return }

        var duration = await self.state.duration(context.server.absoluteString + key)
        if duration == nil {
            duration = try await metadata(key, context: context)?.duration
        }

        var query = [
            URLQueryItem(name: "ratingKey", value: key),
            URLQueryItem(name: "key", value: "/library/metadata/\(key)"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String((positionTicks ?? 0) / PlexMapper.ticksPerMillisecond)),
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
        ]

        if let duration {
            query.append(URLQueryItem(name: "duration", value: String(duration)))
        }

        _ = try await pmsData("/:/timeline", query: query, context: context)
    }
}
