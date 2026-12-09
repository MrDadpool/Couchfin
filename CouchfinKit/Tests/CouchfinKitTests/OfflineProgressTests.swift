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

struct OfflineProgressTests {

    private func tempFile() -> URL {
        makeTempDir().appendingPathComponent("u1/progress.json")
    }

    @Test
    func `record pending and persist`() async throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = OfflineProgressStore(fileURL: file)
        try await store.record(itemID: "b", position: 20, runtime: 100, isPlayed: false, at: t0.addingTimeInterval(10))
        try await store.record(itemID: "a", position: 10, runtime: 100, isPlayed: false, at: t0)
        #expect(await store.pendingSync().map(\.itemID) == ["a", "b"])
        #expect(await store.entry("a")?.needsSync == true)

        let reopened = OfflineProgressStore(fileURL: file)
        #expect(await reopened.entry("b")?.positionSeconds == 20)
        #expect(await reopened.pendingSync().count == 2)
    }

    @Test
    func `mark synced keeps newer write pending`() async throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = OfflineProgressStore(fileURL: file)
        try await store.record(itemID: "a", position: 10, runtime: 100, isPlayed: false, at: t0)
        try await store.markSynced(itemID: "a", upTo: t0)
        #expect(await store.pendingSync().isEmpty)

        try await store.record(itemID: "a", position: 30, runtime: 100, isPlayed: false, at: t0.addingTimeInterval(5))
        try await store.markSynced(itemID: "a", upTo: t0)
        #expect(await store.pendingSync().map(\.positionSeconds) == [30])
    }

    @Test
    func `apply server`() async throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = OfflineProgressStore(fileURL: file)
        try await store.applyServer(itemID: "a", position: 50, isPlayed: false, lastPlayed: t0)
        #expect(await store.entry("a")?.positionSeconds == 50)
        #expect(await store.entry("a")?.needsSync == false)
        try await store.record(itemID: "a", position: 70, runtime: nil, isPlayed: false, at: t0.addingTimeInterval(10))
        try await store.applyServer(itemID: "a", position: 5, isPlayed: false, lastPlayed: t0)
        #expect(await store.entry("a")?.positionSeconds == 70)
    }

    @Test
    func `resume window`() {
        let w = ResumeWindow()
        #expect(w.evaluate(position: 600, runtime: 3600).resumePosition == 600)
        #expect(w.evaluate(position: 600, runtime: 3600).isPlayed == false)
        #expect(w.evaluate(position: 100, runtime: 3600).resumePosition == 0)
        let done = w.evaluate(position: 3300, runtime: 3600)
        #expect(done.resumePosition == 0 && done.isPlayed)
        #expect(w.evaluate(position: 100, runtime: 200).resumePosition == 0)
        #expect(w.evaluate(position: 100, runtime: 200).isPlayed == false)
        #expect(w.evaluate(position: 190, runtime: 200).isPlayed == true)
    }

    private func local(_ pos: Double, at d: Date, sync: Bool = true, played: Bool = false) -> OfflineProgressEntry {
        OfflineProgressEntry(itemID: "a", positionSeconds: pos, isPlayed: played, updatedAt: d, needsSync: sync)
    }

    @Test
    func `planner newest wins`() {
        let older = t0
        let newer = t0.addingTimeInterval(100)
        let l = local(10, at: newer)
        let s = ServerProgress(positionSeconds: 99, isPlayed: false, lastPlayedDate: older)
        #expect(ProgressSyncPlanner.plan(local: l, server: s) == .pushLocal(l))
        let l2 = local(10, at: older)
        let s2 = ServerProgress(positionSeconds: 99, isPlayed: false, lastPlayedDate: newer)
        #expect(ProgressSyncPlanner.plan(local: l2, server: s2) == .takeServer(s2))
    }

    @Test
    func `planner edge cases`() {
        let l = local(10, at: t0)
        let noDate = ServerProgress(positionSeconds: 0, isPlayed: false, lastPlayedDate: nil)
        #expect(ProgressSyncPlanner.plan(local: l, server: noDate) == .pushLocal(l))
        #expect(ProgressSyncPlanner.plan(local: l, server: nil) == .pushLocal(l))
        #expect(ProgressSyncPlanner.plan(local: nil, server: nil) == .inSync)
        #expect(ProgressSyncPlanner.plan(local: nil, server: noDate) == .inSync)
        #expect(ProgressSyncPlanner.plan(local: local(10, at: t0, sync: false), server: nil) == .inSync)
        let s = ServerProgress(positionSeconds: 5, isPlayed: false, lastPlayedDate: t0)
        #expect(ProgressSyncPlanner.plan(local: local(5, at: t0, sync: false), server: s) == .inSync)
    }

    @Test
    func `resume position`() {
        let newer = t0.addingTimeInterval(100)
        let s = ServerProgress(positionSeconds: 99, isPlayed: false, lastPlayedDate: t0)
        #expect(ProgressSyncPlanner.resumePosition(local: local(10, at: newer), server: s) == 10)
        #expect(ProgressSyncPlanner.resumePosition(local: local(10, at: t0.addingTimeInterval(-5)), server: s) == 99)
        #expect(ProgressSyncPlanner.resumePosition(local: local(10, at: newer, played: true), server: s) == 0)
        #expect(ProgressSyncPlanner.resumePosition(local: nil, server: nil) == 0)
    }
}
