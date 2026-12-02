//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import KeychainSwift

/// Identity Couchfin reports to the Jellyfin server in the `Authorization` header.
enum CouchfinIdentity {

    /// `Client` field. Shown in the server dashboard's sessions and devices lists.
    static let clientName = "Couchfin"

    /// `Version` field: the marketing version of the running app.
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.1"
    }

    /// `DeviceId` field. Generated once and kept in the Keychain, so it survives
    /// app updates and reinstalls and never collides with Swiftfin on the same device.
    static let deviceID: String = loadOrCreateDeviceID(
        keychain: Container.shared.keychainService()
    )

    static let deviceIDKey = "couchfin.deviceID"

    static func loadOrCreateDeviceID(keychain: KeychainSwift) -> String {
        if let existing = keychain.get(deviceIDKey), !existing.isEmpty {
            return existing
        }

        let newID = UUID().uuidString
        // After-first-unlock so background downloads and extensions can build clients
        keychain.set(newID, forKey: deviceIDKey, withAccess: .accessibleAfterFirstUnlock)
        return newID
    }
}
