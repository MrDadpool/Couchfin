//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Couchfin: the macOS player.
///
/// Placeholder until M2 (PLAN.md §3b), which replaces it with a player window on the shared
/// `MediaSession`. Keeps the name and initializer the shared navigation routes use.
struct VideoPlayer: View {

    let mediaSession: MediaSession

    @ContentBuilder
    var body: some View {
        ContentUnavailableView(
            "Playback on Mac is coming soon",
            systemImage: "play.rectangle"
        )
    }
}
