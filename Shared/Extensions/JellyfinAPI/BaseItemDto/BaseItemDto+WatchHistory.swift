//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

extension BaseItemDto {

    /// Couchfin: watched at all, such as an episode in progress or a partly watched show, so it can be
    /// marked unplayed even though it is not fully played.
    var hasWatchHistory: Bool {
        guard let userData else { return false }

        return userData.isPlayed == true
            || (userData.playbackPositionTicks ?? 0) > 0
            || (userData.playedPercentage ?? 0) > 0
            || (userData.playCount ?? 0) > 0
            || userData.lastPlayedDate != nil
    }

    /// Couchfin: has a resume position. A rewatch in Continue Watching is still marked played by the server,
    /// so this, not `isPlayed`, decides whether marking played would change anything.
    var isInProgress: Bool {
        (userData?.playbackPositionTicks ?? 0) > 0
    }
}
