//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if DEBUG && targetEnvironment(simulator)
import Foundation
import KeychainSwift

/// Couchfin: keeps debug simulator builds usable when they are built without code signing.
///
/// An unsigned simulator app has no keychain entitlements, so every keychain call fails with
/// `errSecMissingEntitlement` (-34018) and signing in can never be saved. Only in that case, this stores the
/// items in a file inside the app's own simulator container instead. Signed builds use the keychain as
/// normal, and none of this exists in release or device builds.
final class SimulatorKeychainFallback: KeychainSwift {

    private static let missingEntitlement: OSStatus = -34018

    private let fileLock = NSLock()

    private lazy var fileURL: URL = {
        let directory = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "SimulatorKeychainFallback.plist")
    }()

    private func readItems() -> [String: Data] {
        guard let data = try? Data(contentsOf: fileURL),
              let items = try? PropertyListDecoder().decode([String: Data].self, from: data)
        else { return [:] }

        return items
    }

    private func updateItems(_ update: (inout [String: Data]) -> Void) {
        fileLock.lock()
        defer { fileLock.unlock() }

        var items = readItems()
        update(&items)

        if let data = try? PropertyListEncoder().encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    @discardableResult
    override func set(_ value: Data, forKey key: String, withAccess access: KeychainSwiftAccessOptions? = nil) -> Bool {
        if super.set(value, forKey: key, withAccess: access) {
            return true
        }

        guard lastResultCode == Self.missingEntitlement else { return false }

        updateItems { $0[key] = value }
        lastResultCode = noErr
        return true
    }

    override func getData(_ key: String, asReference: Bool = false) -> Data? {
        if let data = super.getData(key, asReference: asReference) {
            return data
        }

        guard lastResultCode == Self.missingEntitlement else { return nil }

        fileLock.lock()
        defer { fileLock.unlock() }

        guard let data = readItems()[key] else { return nil }

        lastResultCode = noErr
        return data
    }

    @discardableResult
    override func delete(_ key: String) -> Bool {
        let deleted = super.delete(key)

        guard lastResultCode == Self.missingEntitlement else { return deleted }

        updateItems { $0[key] = nil }
        lastResultCode = noErr
        return true
    }

    @discardableResult
    override func clear() -> Bool {
        let cleared = super.clear()

        guard lastResultCode == Self.missingEntitlement else { return cleared }

        updateItems { $0.removeAll() }
        lastResultCode = noErr
        return true
    }
}
#endif
