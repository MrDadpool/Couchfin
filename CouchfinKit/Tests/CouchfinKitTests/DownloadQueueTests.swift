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

struct DownloadQueueTests {

    @Test
    func `enqueue and duplicate`() {
        var q = DownloadQueue()
        do { let ok = (q.enqueue(record("a")))
            #expect(ok)
        }
        do { let ok = (!q.enqueue(record("a")))
            #expect(ok)
        }
        #expect(q.records.count == 1)
    }

    @Test
    func `enqueue requeues failed`() {
        var q = DownloadQueue(config: .init(maxAttempts: 1))
        q.enqueue(record("a"))
        q.markStarted(key("a"))
        q.markFailed(key("a"), message: "x", now: t0)
        #expect(q[key("a")]?.state == .failed(message: "x"))
        do { let ok = (q.enqueue(record("a")))
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .queued)
        #expect(q.records.count == 1)
    }

    @Test
    func `concurrency cap and FIFO`() {
        var q = DownloadQueue()
        for id in ["a", "b", "c"] {
            q.enqueue(record(id))
        }
        #expect(q.startable(conditions: conditions(), now: t0) == [key("a"), key("b")])
        q.markStarted(key("a"))
        #expect(q.startable(conditions: conditions(), now: t0) == [key("b")])
        q.markStarted(key("b"))
        #expect(q.startable(conditions: conditions(), now: t0).isEmpty)
    }

    @Test
    func `wifi gating`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        #expect(q.startable(conditions: conditions(expensive: true), now: t0).isEmpty)
        #expect(q.startable(conditions: conditions(expensive: true, cellular: true), now: t0) == [key("a")])
        #expect(q.blockingReason(conditions: conditions(expensive: true)) == .waitingForWiFi)
        #expect(q.blockingReason(conditions: conditions(expensive: true, cellular: true)) == nil)
    }

    @Test
    func `constrained and offline`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        #expect(q.startable(conditions: conditions(constrained: true), now: t0).isEmpty)
        #expect(q.startable(conditions: conditions(online: false), now: t0).isEmpty)
        #expect(q.blockingReason(conditions: conditions(online: false)) == .offline)
        #expect(q.blockingReason(conditions: conditions(constrained: true)) == .waitingForWiFi)
    }

    @Test
    func `storage reserve`() {
        var q = DownloadQueue()
        q.enqueue(record("big", expected: 6 * GB))
        #expect(q.startable(conditions: conditions(free: 10 * GB), now: t0).isEmpty)
        #expect(q.blockingReason(conditions: conditions(free: 10 * GB)) == .lowStorage)

        var q2 = DownloadQueue()
        q2.enqueue(record("small", expected: 2 * GB))
        #expect(q2.startable(conditions: conditions(free: 10 * GB), now: t0) == [key("small")])
        #expect(q2.blockingReason(conditions: conditions(free: 10 * GB)) == nil)

        var q3 = DownloadQueue()
        q3.enqueue(record("unknown"))
        #expect(q3.startable(conditions: conditions(free: 4_900_000_000), now: t0).isEmpty)
        #expect(q3.startable(conditions: conditions(free: 5 * GB), now: t0) == [key("unknown")])
    }

    @Test
    func `remaining bytes count received`() {
        var q = DownloadQueue()
        q.enqueue(record("a", expected: 6 * GB))
        q.markStarted(key("a"))
        q.updateProgress(key("a"), received: 5 * GB, expected: nil)
        q.pause(key("a"), reason: .user)
        q.resume(key("a"))
        #expect(q.startable(conditions: conditions(free: 10 * GB), now: t0) == [key("a")])
    }

    @Test
    func `backoff and give up`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        for delay: TimeInterval in [10, 20, 40, 80] {
            q.markStarted(key("a"))
            do { let ok = (q.markFailed(key("a"), message: "e", now: t0))
                #expect(ok)
            }
            #expect(q[key("a")]?.state == .queued)
            #expect(q[key("a")]?.nextRetryAt == t0.addingTimeInterval(delay))
        }
        q.markStarted(key("a"))
        q.markFailed(key("a"), message: "final", now: t0)
        #expect(q[key("a")]?.state == .failed(message: "final"))
        #expect(q[key("a")]?.attempt == 5)
    }

    @Test
    func `backoff capped`() {
        var q = DownloadQueue(config: .init(maxAttempts: 20))
        q.enqueue(record("a"))
        for _ in 0 ..< 10 {
            q.markStarted(key("a"))
            q.markFailed(key("a"), message: "e", now: t0)
        }
        #expect(q[key("a")]?.nextRetryAt == t0.addingTimeInterval(900))
    }

    @Test
    func `next retry gating`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        q.markStarted(key("a"))
        q.markFailed(key("a"), message: "e", now: t0)
        #expect(q.startable(conditions: conditions(), now: t0.addingTimeInterval(9)).isEmpty)
        #expect(q.startable(conditions: conditions(), now: t0.addingTimeInterval(10)) == [key("a")])
    }

    @Test
    func `retry does not block later records`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        q.enqueue(record("b"))
        q.markStarted(key("a"))
        q.markFailed(key("a"), message: "e", now: t0)
        #expect(q.startable(conditions: conditions(), now: t0) == [key("b")])
    }

    @Test
    func `pause resume remove`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        do { let ok = (q.pause(key("a"), reason: .user))
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .paused(.user))
        #expect(q.startable(conditions: conditions(), now: t0).isEmpty)
        do { let ok = (q.resume(key("a")))
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .queued)
        do { let ok = (q.remove(key("a"))?.id == key("a"))
            #expect(ok)
        }
        #expect(q.records.isEmpty)
        do { let ok = (q.remove(key("a")) == nil)
            #expect(ok)
        }
    }

    @Test
    func `manual resume resets attempts`() {
        var q = DownloadQueue(config: .init(maxAttempts: 1))
        q.enqueue(record("a"))
        q.markStarted(key("a"))
        q.markFailed(key("a"), message: "e", now: t0)
        do { let ok = (q.resume(key("a")))
            #expect(ok)
        }
        #expect(q[key("a")]?.attempt == 0)
        #expect(q[key("a")]?.state == .queued)
    }

    @Test
    func `illegal transitions`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        let before = q
        do { let ok = (!q.markCompleted(key("a"), mediaRelativePath: "x", now: t0))
            #expect(ok)
        }
        do { let ok = (!q.markFailed(key("a"), message: "e", now: t0))
            #expect(ok)
        }
        do { let ok = (!q.updateProgress(key("a"), received: 1, expected: 2))
            #expect(ok)
        }
        do { let ok = (!q.resume(key("a")))
            #expect(ok)
        }
        do { let ok = (!q.markStarted(key("nope")))
            #expect(ok)
        }
        #expect(q == before)
        q.markStarted(key("a"))
        do { let ok = (!q.markStarted(key("a")))
            #expect(ok)
        }
        q.markCompleted(key("a"), mediaRelativePath: "a/m.mkv", now: t0)
        do { let ok = (!q.pause(key("a"), reason: .user))
            #expect(ok)
        }
        do { let ok = (!q.resume(key("a")))
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .completed)
        #expect(q[key("a")]?.completedAt == t0)
        #expect(q[key("a")]?.mediaRelativePath == "a/m.mkv")
    }

    @Test
    func `pause all resume all by reason`() {
        var q = DownloadQueue()
        for id in ["a", "b", "c"] {
            q.enqueue(record(id))
        }
        q.markStarted(key("a"))
        q.pause(key("c"), reason: .user)
        do { let ok = (q.pauseAll(reason: .waitingForWiFi) == [key("a"), key("b")])
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .paused(.waitingForWiFi))
        #expect(q[key("c")]?.state == .paused(.user))
        do { let ok = (q.resumeAll(reason: .waitingForWiFi) == [key("a"), key("b")])
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .queued)
        #expect(q[key("c")]?.state == .paused(.user))
    }

    @Test
    func `removed from server`() {
        var q = DownloadQueue()
        q.enqueue(record("a"))
        do { let ok = (q.markRemovedFromServer(key("a")))
            #expect(ok)
        }
        #expect(q[key("a")]?.state == .removedFromServer)
        do { let ok = (!q.markRemovedFromServer(key("a")))
            #expect(ok)
        }
    }

    @Test
    func `estimated bytes`() {
        #expect(DownloadQuality.original.estimatedBytes(runtimeSeconds: 100, originalSize: 42) == 42)
        #expect(DownloadQuality.transcoded(bitrate: 8_000_000).estimatedBytes(runtimeSeconds: 100, originalSize: nil) == 102_400_000)
        #expect(DownloadQuality.transcoded(bitrate: 8_000_000).estimatedBytes(runtimeSeconds: nil, originalSize: 5) == nil)
        #expect(DownloadQuality.presets == [8_000_000, 4_000_000, 1_500_000])
    }

    @Test
    func `fraction completed`() {
        var r = record("a", expected: 200)
        r.bytesReceived = 50
        #expect(r.fractionCompleted == 0.25)
        #expect(record("b").fractionCompleted == nil)
    }

    @Test
    func `state codable round trip`() throws {
        let states: [DownloadState] = [.queued, .downloading, .paused(.lowStorage), .failed(message: "no"), .completed, .removedFromServer]
        for s in states {
            let data = try JSONEncoder().encode(s)
            #expect(try JSONDecoder().decode(DownloadState.self, from: data) == s)
        }
    }
}

@Test
func `update metadata keeps key and state`() {
    var queue = DownloadQueue()
    let record = DownloadRecord(
        id: DownloadKey(serverID: "s", userID: "u", itemID: "i"),
        quality: .original,
        createdAt: Date(timeIntervalSince1970: 0),
        title: "T",
        itemSnapshot: Data()
    )
    queue.enqueue(record)

    let changed = queue.updateMetadata(record.id) {
        $0.artworkRelativePaths["primary"] = "i/primary.jpg"
        $0.state = .completed
        $0.id = DownloadKey(serverID: "x", userID: "y", itemID: "z")
    }

    #expect(changed)
    #expect(queue[record.id]?.artworkRelativePaths["primary"] == "i/primary.jpg")
    #expect(queue[record.id]?.state == .queued)
    #expect(queue[record.id]?.id == record.id)
}
