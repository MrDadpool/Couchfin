//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Couchfin: the Live TV guide is built on UIKit collection views and is not on macOS yet.
struct EPGView: View {

    @ContentBuilder
    var body: some View {
        ContentUnavailableView(L10n.guide, systemImage: "calendar")
    }
}
