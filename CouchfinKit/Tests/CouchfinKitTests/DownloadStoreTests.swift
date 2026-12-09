//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@testable import CouchfinKit
import Foundation
import Testing

struct DownloadStoreTests {

    private func withStore(_ body: (DownloadStore, URL) async throws -> Void) async throws {
        let root = makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try await body(DownloadStore(rootURL: root), root)
    }

    @Test
    func `missing manifest is empty`() async throws {
        try await withStore { store, _ async throws in
            #expect(try await store.load(serverID: "s", userID: "u").isEmpty)
        }
    }

    @Test
    func `round trip`() async throws {
        try await withStore { store, _ async throws in
            var r = record("a", expected: 1000)
            r.state = .paused(.user)
            r.completedAt = Date(timeIntervalSince1970: 1_800_000_500)
            r.sidecars = [SidecarSubtitle(
                streamIndex: 3,
                language: "eng",
                title: nil,
                codec: "srt",
                relativePath: "a/3.srt",
                isForced: true,
                isDefault: false
            )]
            r.artworkRelativePaths = ["Primary": "a/p.jpg"]
            r.mediaSourceSnapshot = Data([1, 2, 3])
            r.quality = .transcoded(bitrate: 4_000_000)
            try await store.save([r], serverID: "s1", userID: "u1")
            let loaded = try await store.load(serverID: "s1", userID: "u1")
            #expect(loaded == [r])
        }
    }

    @Test
    func `atomic save leaves valid file`() async throws {
        try await withStore { store, root async throws in
            try await store.save([record("a")], serverID: "s1", userID: "u1")
            try await store.save([record("a"), record("b")], serverID: "s1", userID: "u1")
            let dir = root.appendingPathComponent("s1/u1")
            let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            #expect(names == ["manifest.json"])
            let json = try JSONSerialization
                .jsonObject(with: Data(contentsOf: dir.appendingPathComponent("manifest.json"))) as? [String: Any]
            #expect(json?["version"] as? Int == 1)
            #expect((json?["records"] as? [Any])?.count == 2)
        }
    }

    @Test
    func `corrupt manifest throws and is kept`() async throws {
        try await withStore { store, root async throws in
            try await store.save([record("a")], serverID: "s1", userID: "u1")
            let url = root.appendingPathComponent("s1/u1/manifest.json")
            try Data("{ not json".utf8).write(to: url)
            await #expect(throws: DownloadStoreError.self) {
                try await store.load(serverID: "s1", userID: "u1")
            }
            #expect(FileManager.default.fileExists(atPath: url.path))
            #expect(try Data(contentsOf: url) == Data("{ not json".utf8))
        }
    }

    @Test
    func `per user isolation`() async throws {
        try await withStore { store, _ async throws in
            try await store.save([record("a", user: "u1")], serverID: "s1", userID: "u1")
            try await store.save([record("b", user: "u2")], serverID: "s1", userID: "u2")
            #expect(try await store.load(serverID: "s1", userID: "u1").map(\.id.itemID) == ["a"])
            #expect(try await store.load(serverID: "s1", userID: "u2").map(\.id.itemID) == ["b"])
            let folders = await store.allUserFolders()
            #expect(folders.map { "\($0.serverID)/\($0.userID)" } == ["s1/u1", "s1/u2"])
        }
    }

    @Test
    func `root excluded from backup`() async throws {
        try await withStore { store, root async throws in
            try await store.save([], serverID: "s1", userID: "u1")
            let values = try root.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
        }
    }

    @Test
    func `item directory used bytes and delete`() async throws {
        try await withStore { store, _ async throws in
            let k = key("a")
            let dir = try await store.itemDirectory(for: k)
            #expect(FileManager.default.fileExists(atPath: dir.path))
            try Data(count: 1000).write(to: dir.appendingPathComponent("m.mkv"))
            try Data(count: 24).write(to: dir.appendingPathComponent("s.srt"))
            #expect(await store.usedBytes(serverID: "s1", userID: "u1") == 1024)
            #expect(await store.usedBytes(serverID: "s1", userID: "other") == 0)
            try await store.deleteItemFiles(for: k)
            #expect(!FileManager.default.fileExists(atPath: dir.path))
            #expect(await store.usedBytes(serverID: "s1", userID: "u1") == 0)
            try await store.deleteItemFiles(for: k)
        }
    }
}

@Test
func `path safety rejects traversal`() async throws {
    #expect(DownloadPathSafety.isSafeComponent("6e7df88e33fb46e2b5612a1084cd08c0"))
    #expect(DownloadPathSafety.isSafeComponent("806f4934-2624-4696-8b69-91b5c83f7811"))
    #expect(!DownloadPathSafety.isSafeComponent(".."))
    #expect(!DownloadPathSafety.isSafeComponent("../x"))
    #expect(!DownloadPathSafety.isSafeComponent("a/b"))
    #expect(!DownloadPathSafety.isSafeComponent(""))
    #expect(!DownloadPathSafety.isSafeComponent(String(repeating: "a", count: 65)))

    #expect(DownloadPathSafety.safeFileExtension("MKV", fallback: "mkv") == "mkv")
    #expect(DownloadPathSafety.safeFileExtension("mp4", fallback: "mkv") == "mp4")
    #expect(DownloadPathSafety.safeFileExtension("../../x", fallback: "mkv") == "mkv")
    #expect(DownloadPathSafety.safeFileExtension("", fallback: "mp4") == "mp4")
    #expect(DownloadPathSafety.safeFileExtension(nil, fallback: "mp4") == "mp4")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = DownloadStore(rootURL: root)
    let bad = DownloadKey(serverID: "s", userID: "u", itemID: "../../escape")
    #expect(!bad.isSafeForPaths)
    await #expect(throws: DownloadStoreError.self) { try await store.itemDirectory(for: bad) }
    await #expect(throws: DownloadStoreError.self) { try await store.deleteItemFiles(for: bad) }
    await #expect(throws: DownloadStoreError.self) { try await store.save([], serverID: "..", userID: "u") }
}
