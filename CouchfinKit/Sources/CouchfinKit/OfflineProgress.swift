//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Locally tracked playback progress for one item.
public struct OfflineProgressEntry: Codable, Sendable, Equatable {

    public var itemID: String
    public var positionSeconds: Double
    public var runtimeSeconds: Double?
    public var isPlayed: Bool
    public var updatedAt: Date
    public var needsSync: Bool

    public init(
        itemID: String,
        positionSeconds: Double,
        runtimeSeconds: Double? = nil,
        isPlayed: Bool,
        updatedAt: Date,
        needsSync: Bool
    ) {
        self.itemID = itemID
        self.positionSeconds = positionSeconds
        self.runtimeSeconds = runtimeSeconds
        self.isPlayed = isPlayed
        self.updatedAt = updatedAt
        self.needsSync = needsSync
    }
}

/// Per-user offline progress, persisted as JSON.
public actor OfflineProgressStore {

    private let fileURL: URL
    private var entries: [String: OfflineProgressEntry]?

    private struct File: Codable {

        var version: Int
        var entries: [OfflineProgressEntry]
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func load() -> [String: OfflineProgressEntry] {
        if let entries {
            return entries
        }
        var loaded: [String: OfflineProgressEntry] = [:]
        if let data = try? Data(contentsOf: fileURL) {
            let d = JSONDecoder()
            d.dateDecodingStrategy = .iso8601
            if let file = try? d.decode(File.self, from: data) {
                for e in file.entries {
                    loaded[e.itemID] = e
                }
            }
        }
        entries = loaded
        return loaded
    }

    private func persist(_ new: [String: OfflineProgressEntry]) throws {
        entries = new
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        let data = try e.encode(File(version: 1, entries: new.values.sorted { $0.itemID < $1.itemID }))
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    public func entry(_ itemID: String) -> OfflineProgressEntry? {
        load()[itemID]
    }

    /// Records a local playback position and marks it for sync.
    public func record(itemID: String, position: Double, runtime: Double?, isPlayed: Bool, at date: Date) throws {
        var all = load()
        all[itemID] = OfflineProgressEntry(
            itemID: itemID,
            positionSeconds: position,
            runtimeSeconds: runtime,
            isPlayed: isPlayed,
            updatedAt: date,
            needsSync: true
        )
        try persist(all)
    }

    /// Entries waiting to sync, oldest first.
    public func pendingSync() -> [OfflineProgressEntry] {
        load().values.filter(\.needsSync).sorted {
            $0.updatedAt == $1.updatedAt ? $0.itemID < $1.itemID : $0.updatedAt < $1.updatedAt
        }
    }

    /// Clears `needsSync` only if no newer local write happened after `date`.
    public func markSynced(itemID: String, upTo date: Date) throws {
        var all = load()
        guard var e = all[itemID], e.updatedAt <= date, e.needsSync else { return }

        e.needsSync = false
        all[itemID] = e
        try persist(all)
    }

    /// Stores server progress after a refresh, unless a newer unsynced local entry exists.
    public func applyServer(itemID: String, position: Double, isPlayed: Bool, lastPlayed: Date?) throws {
        var all = load()
        let date = lastPlayed ?? .distantPast
        if let local = all[itemID], local.needsSync, local.updatedAt > date {
            return
        }
        all[itemID] = OfflineProgressEntry(
            itemID: itemID,
            positionSeconds: position,
            runtimeSeconds: all[itemID]?.runtimeSeconds,
            isPlayed: isPlayed,
            updatedAt: date,
            needsSync: false
        )
        try persist(all)
    }
}

/// Jellyfin's resume thresholds.
public struct ResumeWindow: Codable, Sendable, Equatable {

    public var minResumePercent: Double
    public var maxResumePercent: Double
    public var minResumeDurationSeconds: Double

    public init(
        minResumePercent: Double = 5,
        maxResumePercent: Double = 90,
        minResumeDurationSeconds: Double = 300
    ) {
        self.minResumePercent = minResumePercent
        self.maxResumePercent = maxResumePercent
        self.minResumeDurationSeconds = minResumeDurationSeconds
    }

    /// Where playback should resume and whether the item counts as played.
    public func evaluate(position: Double, runtime: Double) -> (resumePosition: Double, isPlayed: Bool) {
        guard runtime > 0 else { return (0, false) }

        let pct = position / runtime * 100
        if pct >= maxResumePercent {
            return (0, true)
        }
        if runtime < minResumeDurationSeconds {
            return (0, false)
        }
        if pct < minResumePercent {
            return (0, false)
        }
        return (position, false)
    }
}

/// Progress as reported by the server.
public struct ServerProgress: Sendable, Equatable {

    public var positionSeconds: Double
    public var isPlayed: Bool
    public var lastPlayedDate: Date?

    public init(positionSeconds: Double, isPlayed: Bool, lastPlayedDate: Date?) {
        self.positionSeconds = positionSeconds
        self.isPlayed = isPlayed
        self.lastPlayedDate = lastPlayedDate
    }
}

public enum ProgressSyncDecision: Sendable, Equatable {

    case pushLocal(OfflineProgressEntry)
    case takeServer(ServerProgress)
    case inSync
}

/// Decides which side wins when local and server progress differ.
public enum ProgressSyncPlanner {

    public static func plan(local: OfflineProgressEntry?, server: ServerProgress?) -> ProgressSyncDecision {
        switch (local, server) {
        case (nil, nil):
            return .inSync

        case let (nil, server?):
            return server.lastPlayedDate == nil && server.positionSeconds == 0 && !server.isPlayed
                ? .inSync : .takeServer(server)

        case let (local?, nil):
            return local.needsSync ? .pushLocal(local) : .inSync

        case let (local?, server?):
            guard let serverDate = server.lastPlayedDate else {
                return local.needsSync ? .pushLocal(local) : .inSync
            }

            if local.needsSync && local.updatedAt > serverDate {
                return .pushLocal(local)
            }
            if serverDate > local.updatedAt {
                return .takeServer(server)
            }
            return .inSync
        }
    }

    /// Position from whichever side is newer; 0 if that side is played.
    public static func resumePosition(local: OfflineProgressEntry?, server: ServerProgress?) -> Double {
        switch (local, server) {
        case (nil, nil): return 0
        case let (local?, nil): return local.isPlayed ? 0 : local.positionSeconds
        case let (nil, server?): return server.isPlayed ? 0 : server.positionSeconds
        case let (local?, server?):
            if let d = server.lastPlayedDate, d > local.updatedAt {
                return server.isPlayed ? 0 : server.positionSeconds
            }
            return local.isPlayed ? 0 : local.positionSeconds
        }
    }
}
