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

@Suite("AutoDownloadPlanner")
struct AutoDownloadPlannerTests {

    let rule = AutoDownloadRule(seriesID: "show", seriesName: "Show", quality: .original)

    func episodes(_ count: Int, season: Int = 1, played: Set<Int> = [], size: Int64 = GB) -> [AutoDownloadEpisode] {
        (1 ... count).map { n in
            AutoDownloadEpisode(
                itemID: "s\(season)e\(n)",
                seasonNumber: season,
                episodeNumber: n,
                isPlayed: played.contains(n),
                lastPlayedDate: played.contains(n) ? t0 : nil,
                estimatedBytes: size
            )
        }
    }

    func limits(cap: Int64? = nil, used: Int64 = 0, free: Int64 = 100 * GB) -> AutoDownloadLimits {
        AutoDownloadLimits(storageCapBytes: cap, usedBytes: used, freeBytes: free, minimumFreeBytes: 5 * GB)
    }

    func automatic(_ item: String, expected: Int64 = GB) -> DownloadRecord {
        var r = record(item, expected: expected, state: .completed)
        r.isAutomatic = true
        return r
    }

    func enqueued(_ actions: [AutoDownloadAction]) -> [String] {
        actions.compactMap {
            if case let .enqueue(id) = $0 {
                id
            } else {
                nil
            }
        }
    }

    func deleted(_ actions: [AutoDownloadAction]) -> [String] {
        actions.compactMap {
            if case let .delete(key) = $0 {
                key.itemID
            } else {
                nil
            }
        }
    }

    @Test
    func `downloads the next N unwatched episodes, in order`() {
        let actions = AutoDownloadPlanner.plan(rule: rule, episodes: episodes(10).shuffled(), records: [], limits: limits(), now: t0)
        #expect(enqueued(actions) == ["s1e1", "s1e2", "s1e3"])
    }

    @Test
    func `starts after the last watched episode, skipping unwatched ones before it`() {
        let actions = AutoDownloadPlanner.plan(rule: rule, episodes: episodes(10, played: [1, 4]), records: [], limits: limits(), now: t0)
        #expect(enqueued(actions) == ["s1e5", "s1e6", "s1e7"])
    }

    @Test
    func `crosses into the next season`() {
        let all = episodes(3, season: 1, played: [1, 2]) + episodes(3, season: 2)
        let actions = AutoDownloadPlanner.plan(rule: rule, episodes: all, records: [], limits: limits(), now: t0)
        #expect(enqueued(actions) == ["s1e3", "s2e1", "s2e2"])
    }

    @Test
    func `skips specials`() {
        let all = episodes(2, season: 0) + episodes(3, season: 1)
        let actions = AutoDownloadPlanner.plan(rule: rule, episodes: all, records: [], limits: limits(), now: t0)
        #expect(enqueued(actions) == ["s1e1", "s1e2", "s1e3"])
    }

    @Test
    func `does not queue episodes already downloaded or queued`() {
        let actions = AutoDownloadPlanner.plan(
            rule: rule,
            episodes: episodes(10),
            records: [record("s1e1", state: .completed), record("s1e2")],
            limits: limits(),
            now: t0
        )
        #expect(enqueued(actions) == ["s1e3"])
    }

    @Test
    func `a disabled rule does nothing`() {
        var off = rule
        off.isEnabled = false
        #expect(AutoDownloadPlanner.plan(rule: off, episodes: episodes(5), records: [], limits: limits(), now: t0).isEmpty)
    }

    @Test
    func `deletes watched auto-downloads only after the delay`() {
        var r = rule
        r.deleteWatched = .afterOneDay
        let all = episodes(5, played: [1])
        let records = [automatic("s1e1")]

        let early = AutoDownloadPlanner.plan(rule: r, episodes: all, records: records, limits: limits(), now: t0.addingTimeInterval(3600))
        #expect(deleted(early).isEmpty)

        let late = AutoDownloadPlanner.plan(rule: r, episodes: all, records: records, limits: limits(), now: t0.addingTimeInterval(86400))
        #expect(deleted(late) == ["s1e1"])
    }

    @Test
    func `never deletes manual downloads or with deletion off`() {
        var r = rule
        r.deleteWatched = .immediately
        let all = episodes(5, played: [1, 2])
        let actions = AutoDownloadPlanner.plan(
            rule: r,
            episodes: all,
            records: [record("s1e1", state: .completed), automatic("s1e2")],
            limits: limits(),
            now: t0
        )
        #expect(deleted(actions) == ["s1e2"])

        let off = AutoDownloadPlanner.plan(rule: rule, episodes: all, records: [automatic("s1e2")], limits: limits(), now: t0)
        #expect(deleted(off).isEmpty)
    }

    @Test
    func `stops at the storage cap, counting space freed by deletions`() {
        let capped = AutoDownloadPlanner.plan(rule: rule, episodes: episodes(10), records: [], limits: limits(cap: 2 * GB), now: t0)
        #expect(enqueued(capped) == ["s1e1", "s1e2"])

        var r = rule
        r.deleteWatched = .immediately
        let freed = AutoDownloadPlanner.plan(
            rule: r,
            episodes: episodes(10, played: [1]),
            records: [automatic("s1e1")],
            limits: limits(cap: 2 * GB, used: GB),
            now: t0
        )
        #expect(deleted(freed) == ["s1e1"])
        #expect(enqueued(freed) == ["s1e2", "s1e3"])
    }

    @Test
    func `keeps the free-space floor`() {
        let actions = AutoDownloadPlanner.plan(rule: rule, episodes: episodes(10), records: [], limits: limits(free: 6 * GB + 1), now: t0)
        #expect(enqueued(actions) == ["s1e1"])
    }
}

@Suite("AutoDownloadRuleStore")
struct AutoDownloadRuleStoreTests {

    @Test
    func `saves, reads back and removes rules`() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "rules-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = AutoDownloadRuleStore(fileURL: url)
        try await store.save(AutoDownloadRule(seriesID: "b", seriesName: "Beta", quality: .transcoded(bitrate: 4_000_000)))
        try await store.save(AutoDownloadRule(seriesID: "a", seriesName: "Alpha", quality: .original, deleteWatched: .afterSevenDays))

        let reopened = AutoDownloadRuleStore(fileURL: url)
        #expect(await reopened.all().map(\.seriesName) == ["Alpha", "Beta"])
        #expect(await reopened.rule(seriesID: "a")?.deleteWatched == .afterSevenDays)

        try await reopened.remove(seriesID: "a")
        #expect(await AutoDownloadRuleStore(fileURL: url).all().map(\.seriesID) == ["b"])
    }

    @Test
    func `old manifests without isAutomatic decode as manual downloads`() throws {
        var legacy = record("x", state: .completed)
        legacy.isAutomatic = nil
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "isAutomatic")
        let decoded = try JSONDecoder().decode(DownloadRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.isAutomatic == nil)
    }
}
