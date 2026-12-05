//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Couchfin: the macOS player's view state.
///
/// The iOS/tvOS `ViewState` (Shared/Views/VideoPlayer/Container) drives the UIKit player container and
/// is not built for macOS. M2 grows this into the Mac player's state; for now it carries what the
/// shared video layout and supplements read.
extension VideoPlayer {

    @MainActor
    @Observable
    final class ViewState {

        enum AspectFillBehavior {

            case fit
            case fill
        }

        enum Focus {

            static func supplementContent(_ id: String) -> String {
                "player.supplementContent.\(id)"
            }
        }

        var aspectFillBehavior: AspectFillBehavior = .fit
        var zoom = VideoZoom()
        var isCompact = false
        var supplementInsets: EdgeInsets = .zero
    }
}
