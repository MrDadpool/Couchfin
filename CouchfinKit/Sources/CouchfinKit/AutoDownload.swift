//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// MARK: - Rule

/// When auto-download deletes an episode it downloaded, after it was watched.
public enum WatchedDeletion: String, Codable, Sendable, CaseIterable {

    case never
    case immediately
    case afterOneDay
    case afterSevenDays

    /// Seconds after the episode was last played; nil for never.
    public var delay: TimeInterval? {
        switch self {
        case .never: nil
        case .immediately: 0
        case .afterOneDay: 86400
        case .afterSevenDays: 7 * 86400
        }
    }
}

/// Keep the next episodes of a show downloaded (Phase 2).
public struct AutoDownloadRule: Codable, Sendable, Equatable, Identifiable {

    public var seriesID: String
    public var seriesName: String
    public var isEnabled: Bool
    /// How many unwatched episodes to keep on the device.
    public var keepUnwatched: Int
    public var quality: DownloadQuality
    public var deleteWatched: WatchedDeletion

    public var id: String {
        seriesID
    }

    public static let defaultKeepUnwatched = 3
    public static let keepUnwatchedChoices = [1, 2, 3, 5, 10]

    public init(
        seriesID: String,
        seriesName: String,
        isEnabled: Bool = true,
        keepUnwatched: Int = AutoDownloadRule.defaultKeepUnwatched,
        quality: DownloadQuality,
        deleteWatched: WatchedDeletion = .never
    ) {
        self.seriesID = seriesID
        self.seriesName = seriesName
        self.isEnabled = isEnabled
        self.keepUnwatched = keepUnwatched
        self.quality = quality
        self.deleteWatched = deleteWatched
    }
}

// MARK: - Planner

/// An episode of the show as the server reports it.
public struct AutoDownloadEpisode: Sendable, Equatable {

    public var itemID: String
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var isPlayed: Bool
    public var lastPlayedDate: Date?
    public var estimatedBytes: Int64?

    public init(
        itemID: String,
        seasonNumber: Int?,
        episodeNumber: Int?,
        isPlayed: Bool,
        lastPlayedDate: Date? = nil,
        estimatedBytes: Int64? = nil
    ) {
        self.itemID = itemID
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.isPlayed = isPlayed
        self.lastPlayedDate = lastPlayedDate
        self.estimatedBytes = estimatedBytes
    }
}

/// Space limits for new auto-downloads.
public struct AutoDownloadLimits: Sendable, Equatable {

    /// All downloads of this user may not grow past this; nil for no cap.
    public var storageCapBytes: Int64?
    /// Size of this user's downloads now.
    public var usedBytes: Int64
    /// Free space on the device now.
    public var freeBytes: Int64
    /// Space to always leave free (the download queue's own floor).
    public var minimumFreeBytes: Int64

    public init(storageCapBytes: Int64?, usedBytes: Int64, freeBytes: Int64, minimumFreeBytes: Int64) {
        self.storageCapBytes = storageCapBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.minimumFreeBytes = minimumFreeBytes
    }
}

public enum AutoDownloadAction: Equatable, Sendable {

    case enqueue(itemID: String)
    case delete(DownloadKey)
}

/// Decides which episodes of one show to download and which watched auto-downloads to delete.
public enum AutoDownloadPlanner {

    /// - Parameters:
    ///   - episodes: the show's episodes from the server (any order).
    ///   - records: this user's downloads of the show.
    /// - Returns: deletions first, then downloads in episode order.
    public static func plan(
        rule: AutoDownloadRule,
        episodes: [AutoDownloadEpisode],
        records: [DownloadRecord],
        limits: AutoDownloadLimits,
        now: Date
    ) -> [AutoDownloadAction] {
        guard rule.isEnabled else { return [] }

        let episodesByID = Dictionary(episodes.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        let recordsByID = Dictionary(records.map { ($0.id.itemID, $0) }, uniquingKeysWith: { first, _ in first })

        // Watched auto-downloads past their delay. Manual downloads are never deleted.
        var actions: [AutoDownloadAction] = []
        var freedBytes: Int64 = 0

        if let delay = rule.deleteWatched.delay {
            for record in records where record.isAutomatic == true {
                guard let episode = episodesByID[record.id.itemID], episode.isPlayed else { continue }

                let playedAt = episode.lastPlayedDate ?? .distantPast
                guard playedAt.addingTimeInterval(delay) <= now else { continue }

                actions.append(.delete(record.id))
                freedBytes += record.bytesExpected ?? record.bytesReceived
            }
        }

        // The next unwatched episodes after the last one watched. Specials (season 0) are skipped.
        let ordered = episodes
            .filter { $0.seasonNumber != 0 }
            .sorted { lhs, rhs in
                let l = (lhs.seasonNumber ?? .max, lhs.episodeNumber ?? .max)
                let r = (rhs.seasonNumber ?? .max, rhs.episodeNumber ?? .max)
                return l < r
            }
        let start = (ordered.lastIndex(where: \.isPlayed).map { $0 + 1 }) ?? 0
        let wanted = ordered[start...].filter { !$0.isPlayed }.prefix(max(0, rule.keepUnwatched))

        var used = limits.usedBytes - freedBytes
        var free = limits.freeBytes + freedBytes

        for episode in wanted where recordsByID[episode.itemID] == nil {
            let size = episode.estimatedBytes ?? 0

            if let cap = limits.storageCapBytes, used + size > cap {
                break
            }
            if free - size < limits.minimumFreeBytes {
                break
            }

            actions.append(.enqueue(itemID: episode.itemID))
            used += size
            free -= size
        }

        return actions
    }
}

// MARK: - Rule store

/// A user's auto-download rules, one JSON file, written atomically.
public actor AutoDownloadRuleStore {

    private let fileURL: URL
    private var rules: [String: AutoDownloadRule]?

    private struct File: Codable {

        var version: Int
        var rules: [AutoDownloadRule]
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func load() -> [String: AutoDownloadRule] {
        if let rules {
            return rules
        }

        var loaded: [String: AutoDownloadRule] = [:]
        if let data = try? Data(contentsOf: fileURL), let file = try? JSONDecoder().decode(File.self, from: data) {
            for rule in file.rules {
                loaded[rule.seriesID] = rule
            }
        }
        rules = loaded
        return loaded
    }

    public func all() -> [AutoDownloadRule] {
        load().values.sorted { $0.seriesName.localizedStandardCompare($1.seriesName) == .orderedAscending }
    }

    public func rule(seriesID: String) -> AutoDownloadRule? {
        load()[seriesID]
    }

    public func save(_ rule: AutoDownloadRule) throws {
        var all = load()
        all[rule.seriesID] = rule
        try persist(all)
    }

    public func remove(seriesID: String) throws {
        var all = load()
        guard all.removeValue(forKey: seriesID) != nil else { return }

        try persist(all)
    }

    private func persist(_ new: [String: AutoDownloadRule]) throws {
        rules = new
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(File(version: 1, rules: new.values.sorted { $0.seriesID < $1.seriesID }))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
