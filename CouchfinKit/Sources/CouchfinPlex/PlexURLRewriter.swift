//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Image addresses never go through the app's API session: the image loader and the player open them
/// directly. So a Jellyfin image address for a Plex server is rewritten to Plex's image resizer.
///
/// `…/Items/plex-5/Images/Primary?maxWidth=300&tag=/library/metadata/5/thumb/1700000000`
/// becomes `…/photo/:/transcode?url=/library/metadata/5/thumb/1700000000&width=300&height=900&minSize=1&upscale=1&X-Plex-Token=…`
public enum PlexURLRewriter {

    public static func rewrite(_ url: URL, token: String?) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }

        let segments = components.path.split(separator: "/").map { $0.lowercased() }
        let query = components.queryItems ?? []

        func value(_ name: String) -> String? {
            query.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
        }

        // Person, user and splash images: Plex has none at these addresses.
        if segments.first == "users" || segments.first == "userimage" || segments.first == "branding" {
            return nil
        }

        guard segments.count >= 4, segments[0] == "items", segments[2] == "images" else {
            return url
        }
        guard let tag = value("tag"), tag.hasPrefix("/") || tag.lowercased().hasPrefix("http") else {
            return nil
        }

        let width = value("maxWidth").flatMap(Int.init) ?? value("width").flatMap(Int.init)
        let height = value("maxHeight").flatMap(Int.init) ?? value("height").flatMap(Int.init)

        var items: [URLQueryItem]
        if width == nil, height == nil {
            // No size asked: the original image (only a server path can be served directly).
            guard tag.hasPrefix("/") else {
                items = [
                    URLQueryItem(name: "url", value: tag),
                    URLQueryItem(name: "width", value: "1920"),
                    URLQueryItem(name: "height", value: "1920")
                ]
                components.path = "/photo/:/transcode"
                return finish(&components, items: items, token: token)
            }

            var original = URLComponents(string: tag) ?? URLComponents()
            original.scheme = components.scheme
            original.host = components.host
            original.port = components.port
            var originalItems = original.queryItems ?? []
            if let token {
                originalItems.append(URLQueryItem(name: "X-Plex-Token", value: token))
            }
            original.queryItems = originalItems.isEmpty ? nil : originalItems
            return original.url
        }

        // Plex's resizer wants both sides and fits the image inside them.
        let boxWidth = width ?? (height.map { $0 * 3 } ?? 1920)
        let boxHeight = height ?? boxWidth * 3

        items = [
            URLQueryItem(name: "url", value: tag),
            URLQueryItem(name: "width", value: String(boxWidth)),
            URLQueryItem(name: "height", value: String(boxHeight)),
            URLQueryItem(name: "minSize", value: "1"),
            URLQueryItem(name: "upscale", value: "1"),
        ]

        if value("format")?.lowercased() == "png" || segments[3] == "logo" {
            items.append(URLQueryItem(name: "format", value: "png"))
        }

        components.path = "/photo/:/transcode"
        return finish(&components, items: items, token: token)
    }

    private static func finish(_ components: inout URLComponents, items: [URLQueryItem], token: String?) -> URL? {
        var items = items
        if let token {
            items.append(URLQueryItem(name: "X-Plex-Token", value: token))
        }

        components.queryItems = items
        return components.url
    }
}
