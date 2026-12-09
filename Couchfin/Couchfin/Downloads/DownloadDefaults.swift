//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import Defaults
import Foundation

extension DownloadQuality: Defaults.Serializable {}

extension Defaults.Keys {

    /// Couchfin: offline download settings. App-wide, so they apply to every user on the device.
    enum Downloads {

        /// Off by default: downloads wait for Wi-Fi.
        static let allowCellular = Key<Bool>("couchfinDownloadsAllowCellular", default: false, suite: .appSuite)

        /// Preselected in the quality sheet.
        static let lastQuality = Key<DownloadQuality>("couchfinDownloadsLastQuality", default: .original, suite: .appSuite)

        /// Auto-download (Phase 2) queues new episodes only while the device is charging.
        static let autoDownloadChargingOnly = Key<Bool>("couchfinAutoDownloadChargingOnly", default: false, suite: .appSuite)

        /// Auto-download stops queueing once a user's downloads reach this many GB; 0 for no limit.
        static let autoDownloadStorageCapGB = Key<Int>("couchfinAutoDownloadStorageCapGB", default: 0, suite: .appSuite)

        static let storageCapChoicesGB = [0, 10, 25, 50, 100, 200]
    }
}

extension Array {

    /// Couchfin: a copy with `element` inserted at `index`, clamped to the array's bounds.
    func inserting(_ element: Element, at index: Int) -> [Element] {
        var copy = self
        copy.insert(element, at: Swift.min(Swift.max(index, 0), copy.count))
        return copy
    }
}
