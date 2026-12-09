//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@testable import CouchfinKit
import Foundation

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let GB: Int64 = 1_000_000_000

func key(_ item: String, user: String = "u1", server: String = "s1") -> DownloadKey {
    DownloadKey(serverID: server, userID: user, itemID: item)
}

func record(_ item: String, user: String = "u1", expected: Int64? = nil, state: DownloadState = .queued) -> DownloadRecord {
    DownloadRecord(
        id: key(item, user: user),
        quality: .original,
        state: state,
        bytesExpected: expected,
        createdAt: t0,
        title: "Title \(item)",
        itemSnapshot: Data("snap-\(item)".utf8)
    )
}

func conditions(
    online: Bool = true,
    expensive: Bool = false,
    cellular: Bool = false,
    constrained: Bool = false,
    free: Int64 = 100 * GB
) -> DownloadConditions {
    DownloadConditions(
        isOnline: online,
        isExpensiveNetwork: expensive,
        cellularAllowed: cellular,
        isConstrained: constrained,
        freeBytes: free
    )
}

func makeTempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("CouchfinKitTests-\(UUID().uuidString)")
}
