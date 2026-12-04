//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

/// Couchfin: items built from files on the device rather than a Jellyfin server.
enum CouchfinLocalItem {

    static let idPrefix = "couchfin-local-"
}

extension BaseItemDto {

    /// Local files never exist on the server, so server-only features (segments, reports) skip them.
    var isCouchfinLocalFile: Bool {
        id?.hasPrefix(CouchfinLocalItem.idPrefix) == true
    }
}
