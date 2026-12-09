//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Current device conditions that gate starting downloads.
public struct DownloadConditions: Sendable, Equatable {

    public var isOnline: Bool
    /// Cellular or personal hotspot.
    public var isExpensiveNetwork: Bool
    public var cellularAllowed: Bool
    /// Low Data Mode.
    public var isConstrained: Bool
    public var freeBytes: Int64

    public init(
        isOnline: Bool = true,
        isExpensiveNetwork: Bool = false,
        cellularAllowed: Bool = false,
        isConstrained: Bool = false,
        freeBytes: Int64
    ) {
        self.isOnline = isOnline
        self.isExpensiveNetwork = isExpensiveNetwork
        self.cellularAllowed = cellularAllowed
        self.isConstrained = isConstrained
        self.freeBytes = freeBytes
    }
}

/// Free-space rules for starting downloads.
public struct StoragePolicy: Sendable, Equatable {

    public var reserveBytes: Int64

    public init(reserveBytes: Int64 = 5_000_000_000) {
        self.reserveBytes = reserveBytes
    }
}

/// Queue tuning.
public struct DownloadQueueConfig: Sendable, Equatable {

    public var concurrencyLimit: Int
    public var maxAttempts: Int
    public var backoffBase: TimeInterval
    public var backoffCap: TimeInterval
    public var storage: StoragePolicy

    public init(
        concurrencyLimit: Int = 2,
        maxAttempts: Int = 5,
        backoffBase: TimeInterval = 10,
        backoffCap: TimeInterval = 15 * 60,
        storage: StoragePolicy = StoragePolicy()
    ) {
        self.concurrencyLimit = concurrencyLimit
        self.maxAttempts = maxAttempts
        self.backoffBase = backoffBase
        self.backoffCap = backoffCap
        self.storage = storage
    }
}

/// Pure state machine for the download queue. All time is passed in.
public struct DownloadQueue: Sendable, Equatable {

    public var config: DownloadQueueConfig
    private var order: [DownloadKey] = []
    private var storage: [DownloadKey: DownloadRecord] = [:]

    public init(config: DownloadQueueConfig = DownloadQueueConfig(), records: [DownloadRecord] = []) {
        self.config = config
        for record in records where storage[record.id] == nil {
            order.append(record.id)
            storage[record.id] = record
        }
    }

    /// All records in insertion order.
    public var records: [DownloadRecord] {
        order.compactMap { storage[$0] }
    }

    public subscript(key: DownloadKey) -> DownloadRecord? {
        storage[key]
    }

    /// Edits a record's files and metadata (sidecars, artwork). Its key and state are kept, so
    /// state changes still go through the transition methods.
    @discardableResult
    public mutating func updateMetadata(_ key: DownloadKey, _ body: (inout DownloadRecord) -> Void) -> Bool {
        guard var record = storage[key] else { return false }

        let id = record.id
        let state = record.state
        body(&record)
        record.id = id
        record.state = state
        storage[key] = record
        return true
    }

    // MARK: Enqueue

    /// Adds a record as queued. A failed record with the same key is replaced and re-queued.
    @discardableResult
    public mutating func enqueue(_ record: DownloadRecord) -> Bool {
        var record = record
        if let existing = storage[record.id] {
            guard case .failed = existing.state else { return false }

            record.state = .queued
            record.attempt = 0
            record.nextRetryAt = nil
            storage[record.id] = record
            return true
        }
        record.state = .queued
        order.append(record.id)
        storage[record.id] = record
        return true
    }

    // MARK: Gating

    /// Why nothing can start right now, if anything.
    public func blockingReason(conditions: DownloadConditions) -> DownloadPauseReason? {
        if !conditions.isOnline {
            return .offline
        }
        if conditions.isExpensiveNetwork && !conditions.cellularAllowed {
            return .waitingForWiFi
        }
        if conditions.isConstrained {
            return .waitingForWiFi
        }
        if let first = records.first(where: { $0.state == .queued }),
           !hasRoom(for: first, freeBytes: conditions.freeBytes) {
            return .lowStorage
        }
        return nil
    }

    private func networkBlocks(_ c: DownloadConditions) -> Bool {
        !c.isOnline || (c.isExpensiveNetwork && !c.cellularAllowed) || c.isConstrained
    }

    private func hasRoom(for record: DownloadRecord, freeBytes: Int64) -> Bool {
        let reserve = config.storage.reserveBytes
        guard let expected = record.bytesExpected else { return freeBytes >= reserve }

        let remaining = max(0, expected - record.bytesReceived)
        return freeBytes - remaining >= reserve
    }

    /// Keys that may start now, FIFO, honoring the concurrency limit.
    public func startable(conditions: DownloadConditions, now: Date) -> [DownloadKey] {
        guard !networkBlocks(conditions) else { return [] }

        let active = records.count(where: { $0.state == .downloading })
        var slots = config.concurrencyLimit - active
        guard slots > 0 else { return [] }

        var result: [DownloadKey] = []
        for record in records where record.state == .queued {
            if let retry = record.nextRetryAt, retry > now {
                continue
            }
            guard hasRoom(for: record, freeBytes: conditions.freeBytes) else { continue }

            result.append(record.id)
            slots -= 1
            if slots == 0 {
                break
            }
        }
        return result
    }

    // MARK: Transitions

    @discardableResult
    public mutating func markStarted(_ key: DownloadKey) -> Bool {
        guard var r = storage[key], r.state == .queued else { return false }

        r.state = .downloading
        r.nextRetryAt = nil
        storage[key] = r
        return true
    }

    @discardableResult
    public mutating func updateProgress(_ key: DownloadKey, received: Int64, expected: Int64?) -> Bool {
        guard var r = storage[key], r.state == .downloading else { return false }

        r.bytesReceived = received
        if let expected {
            r.bytesExpected = expected
        }
        storage[key] = r
        return true
    }

    @discardableResult
    public mutating func markCompleted(_ key: DownloadKey, mediaRelativePath: String, now: Date) -> Bool {
        guard var r = storage[key], r.state == .downloading else { return false }

        r.state = .completed
        r.mediaRelativePath = mediaRelativePath
        r.completedAt = now
        r.nextRetryAt = nil
        if let expected = r.bytesExpected {
            r.bytesReceived = expected
        }
        storage[key] = r
        return true
    }

    /// Records a failed attempt; retries with exponential backoff until `maxAttempts`.
    @discardableResult
    public mutating func markFailed(_ key: DownloadKey, message: String, now: Date) -> Bool {
        guard var r = storage[key], r.state == .downloading else { return false }

        r.attempt += 1
        if r.attempt < config.maxAttempts {
            let delay = min(config.backoffCap, config.backoffBase * pow(2, Double(r.attempt - 1)))
            r.state = .queued
            r.nextRetryAt = now.addingTimeInterval(delay)
        } else {
            r.state = .failed(message: message)
            r.nextRetryAt = nil
        }
        storage[key] = r
        return true
    }

    @discardableResult
    public mutating func pause(_ key: DownloadKey, reason: DownloadPauseReason) -> Bool {
        guard var r = storage[key] else { return false }

        switch r.state {
        case .queued, .downloading:
            r.state = .paused(reason)
            storage[key] = r
            return true

        default:
            return false
        }
    }

    /// Manual resume from paused or failed; resets the attempt count.
    @discardableResult
    public mutating func resume(_ key: DownloadKey) -> Bool {
        guard var r = storage[key] else { return false }

        switch r.state {
        case .paused, .failed:
            r.state = .queued
            r.attempt = 0
            r.nextRetryAt = nil
            storage[key] = r
            return true

        default:
            return false
        }
    }

    /// Pauses every queued or downloading record. Returns the affected keys.
    @discardableResult
    public mutating func pauseAll(reason: DownloadPauseReason) -> [DownloadKey] {
        order.filter { pause($0, reason: reason) }
    }

    /// Resumes records paused for exactly this reason. Returns the affected keys.
    @discardableResult
    public mutating func resumeAll(reason: DownloadPauseReason) -> [DownloadKey] {
        var resumed: [DownloadKey] = []
        for key in order {
            guard var r = storage[key], r.state == .paused(reason) else { continue }

            r.state = .queued
            storage[key] = r
            resumed.append(key)
        }
        return resumed
    }

    @discardableResult
    public mutating func remove(_ key: DownloadKey) -> DownloadRecord? {
        guard let r = storage.removeValue(forKey: key) else { return nil }

        order.removeAll { $0 == key }
        return r
    }

    @discardableResult
    public mutating func markRemovedFromServer(_ key: DownloadKey) -> Bool {
        guard var r = storage[key] else { return false }

        if r.state == .removedFromServer {
            return false
        }
        r.state = .removedFromServer
        r.nextRetryAt = nil
        storage[key] = r
        return true
    }
}
