//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Couchfin: raises mpv's output level. Films are mixed far quieter than music and other apps, and Apple's
/// Dolby decoder lowers them further to the track's dialogue level, so playback needs the phone near full volume.
///
/// A boost needs PCM audio, so it also has mpv decode Dolby (AC-3, E-AC-3) itself instead of passing it to Apple.
/// Surround still reaches Apple's spatializer; only Atmos object data is lost while a boost is on.
enum VolumeBoost: Int, CaseIterable, Displayable, Storable {

    case off = 0
    case low = 3
    case medium = 6
    case high = 9
    case max = 12

    var displayTitle: String {
        switch self {
        case .off:
            L10n.off
        default:
            L10n.volumeBoostDecibels(rawValue.formatted())
        }
    }

    /// mpv `volume-gain`, in decibels. Its default ceiling is 12 dB.
    var mpvOptions: [String: String] {
        self == .off ? [:] : ["volume-gain": String(rawValue)]
    }
}
