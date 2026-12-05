//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Nuke

/// Couchfin: image and color types for code shared with the macOS app.
///
/// These are Nuke's own aliases (UIImage/UIColor on iOS and tvOS, NSImage/NSColor on macOS), restated
/// here so files that don't import Nuke can use them too.
typealias PlatformImage = Nuke.PlatformImage
typealias PlatformColor = Nuke.PlatformColor
