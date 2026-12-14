//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinPlex
import Foundation
import JellyfinAPI

// Couchfin: a Plex server is reached through `PlexBridge`, which answers the app's Jellyfin requests from
// Plex. The bridge reports itself as "Plex Media Server" in `/System/Info/Public`, which is how a saved
// server is known to be Plex.

extension PublicSystemInfo {

    var isPlex: Bool {
        productName == PlexBridge.productName
    }
}

extension ServerState {

    /// From the public info saved when the server was added or last refreshed.
    var isPlex: Bool {
        StoredValues[.Server.publicInfo(id: id)].isPlex
    }
}

extension URLSessionConfiguration {

    /// The app's session configuration, with requests answered by `PlexBridge` for a Plex server.
    static func couchfin(isPlex: Bool) -> URLSessionConfiguration {
        isPlex ? .plexBridge(from: .couchfin) : .couchfin
    }
}

extension JellyfinClient {

    /// A client set up for a Plex server (`configureForPlex`).
    var isPlex: Bool {
        urlRewriter != nil
    }

    /// Image and stream URLs skip the API session, so they are rewritten to Plex's own addresses.
    func configureForPlex(accessToken: String?) {
        urlRewriter = { url in
            PlexURLRewriter.rewrite(url, token: accessToken)
        }
    }
}
