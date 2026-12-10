//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get
import JellyfinAPI

// Couchfin: Emby 4.x speaks the same API family as Jellyfin, but serves per-user endpoints under
// `/Users/{id}/…` and reads the token from `X-Emby-Token`. The vendored SDK already decodes Emby's
// responses leniently; this adapts the requests.

extension PublicSystemInfo {

    /// Emby 4.x sends no `ProductName` (seen on 4.10.3); Jellyfin always sends "Jellyfin Server" and is
    /// numbered 10.x. So no product name and a major version below 10 also means Emby.
    var isEmby: Bool {
        if let productName {
            return productName.localizedCaseInsensitiveContains("emby")
        }

        guard let major = version?.split(separator: ".").first.flatMap({ Int($0) }) else { return false }

        return major < 10
    }
}

extension ServerState {

    /// From the public info saved when the server was added or last refreshed.
    var isEmby: Bool {
        StoredValues[.Server.publicInfo(id: id)].isEmby
    }
}

/// Rewrites Jellyfin request paths to Emby's just before each request is sent.
final class EmbyRequestAdapter: APIClientDelegate, @unchecked Sendable {

    private let userID: String?

    init(userID: String?) {
        self.userID = userID
    }

    func client(_ client: APIClient, willSendRequest request: inout URLRequest) async throws {
        guard let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }

        components.path = EmbyPaths.rewrite(
            path: components.path,
            method: request.httpMethod ?? "GET",
            query: components.queryItems ?? [],
            userID: userID
        )

        if let rewritten = components.url, rewritten != url {
            request.url = rewritten
        }

        // The SDK sends the token inside `Authorization: MediaBrowser …, Token=…`; Emby documents X-Emby-Token.
        if let authorization = request.value(forHTTPHeaderField: "Authorization"),
           let token = Self.token(in: authorization) {
            request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
    }

    /// For `JellyfinClient.urlPathRewriter`: image and stream URLs are not sent through the delegate.
    static func urlPathRewriter(userID: String?) -> @Sendable (String, [URLQueryItem]) -> String {
        { path, query in
            EmbyPaths.rewrite(path: path, method: "GET", query: query, userID: userID)
        }
    }

    private static func token(in authorization: String) -> String? {
        authorization
            .components(separatedBy: ",")
            .lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("Token=") }
            .map { String($0.dropFirst("Token=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }
}
