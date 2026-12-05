//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CollectionHStack
import CollectionVGrid

/// Couchfin: stand-in for `UIScrollView.ContentInsetAdjustmentBehavior`, which macOS doesn't have.
enum ContentInsetAdjustmentBehavior {

    case automatic
    case scrollableAxes
    case never
    case always
}

extension CollectionHStack {

    /// - Important: This does nothing on macOS; scroll views there have no safe-area insets to adjust.
    func contentInsetAdjustmentBehavior(_ behavior: ContentInsetAdjustmentBehavior) -> Self {
        self
    }
}

extension CollectionVGrid {

    /// - Important: This does nothing on macOS; scroll views there have no safe-area insets to adjust.
    func contentInsetAdjustmentBehavior(_ behavior: ContentInsetAdjustmentBehavior) -> Self {
        self
    }
}
