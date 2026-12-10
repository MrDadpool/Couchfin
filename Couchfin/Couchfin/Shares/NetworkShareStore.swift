//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import KeychainSwift
import Logging
import Observation

/// A WebDAV folder on a NAS or computer that Couchfin browses and streams from. The password is kept in
/// the Keychain, never in this record.
struct NetworkShare: Codable, Hashable, Identifiable {

    let id: String
    var name: String
    /// The share's root, always ending in a slash so relative paths resolve inside it.
    var url: URL
    var username: String?

    var displayAddress: String {
        url.host(percentEncoded: false) ?? url.absoluteString
    }
}

@MainActor
@Observable
final class NetworkShareStore {

    static let shared = NetworkShareStore()

    private(set) var shares: [NetworkShare] = []

    @ObservationIgnored
    private let logger = Logger.couchfin()

    private init() {
        load()
    }

    func share(id: String) -> NetworkShare? {
        shares.first { $0.id == id }
    }

    /// Adds a share, or replaces the one with the same ID. A nil password keeps the saved one.
    func save(_ share: NetworkShare, password: String?) {
        if let password {
            setPassword(password, for: share.id)
        }

        if let index = shares.firstIndex(where: { $0.id == share.id }) {
            shares[index] = share
        } else {
            shares.append(share)
        }

        shares.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persist()
    }

    func remove(_ share: NetworkShare) {
        shares.removeAll { $0.id == share.id }
        keychain.delete(Self.passwordKey(for: share.id))
        persist()
    }

    // MARK: - Credentials

    func password(for shareID: String) -> String? {
        keychain.get(Self.passwordKey(for: shareID))
    }

    func credentials(for share: NetworkShare) -> WebDAVCredentials? {
        guard let username = share.username?.nilIfBlank else { return nil }

        return WebDAVCredentials(username: username, password: password(for: share.id) ?? "")
    }

    private func setPassword(_ password: String, for shareID: String) {
        let key = Self.passwordKey(for: shareID)

        if password.isEmpty {
            keychain.delete(key)
        } else {
            keychain.set(password, forKey: key, withAccess: .accessibleAfterFirstUnlock)
        }
    }

    private var keychain: KeychainSwift {
        Container.shared.keychainService()
    }

    private static func passwordKey(for shareID: String) -> String {
        "couchfin.networkShare.password.\(shareID)"
    }

    // MARK: - Storage

    private static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "NetworkShares.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }

        do {
            shares = try JSONDecoder().decode([NetworkShare].self, from: data)
        } catch {
            logger.error("Unable to read saved network shares: \(error.localizedDescription)")
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(shares).write(
                to: Self.fileURL,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            logger.error("Unable to save network shares: \(error.localizedDescription)")
        }
    }
}
