//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Identifies one downloaded item for one user on one server.
public struct DownloadKey: Hashable, Codable, Sendable {

    public var serverID: String
    public var userID: String
    public var itemID: String

    public init(serverID: String, userID: String, itemID: String) {
        self.serverID = serverID
        self.userID = userID
        self.itemID = itemID
    }
}

/// Requested download quality.
public enum DownloadQuality: Hashable, Codable, Sendable {

    case original
    case transcoded(bitrate: Int)

    /// Offered transcode bitrates (bits per second), highest first.
    public static let presets: [Int] = [8_000_000, 4_000_000, 1_500_000]

    static let audioOverheadBitrate = 192_000

    /// Estimated download size in bytes, or nil if unknown.
    public func estimatedBytes(runtimeSeconds: Double?, originalSize: Int64?) -> Int64? {
        switch self {
        case .original:
            return originalSize
        case let .transcoded(bitrate):
            guard let runtimeSeconds, runtimeSeconds > 0 else { return nil }

            let bits = Double(bitrate + Self.audioOverheadBitrate) * runtimeSeconds
            return Int64(bits / 8)
        }
    }
}

/// Why a download is paused.
public enum DownloadPauseReason: String, Hashable, Codable, Sendable {

    case user
    case waitingForWiFi
    case lowStorage
    case offline
}

/// Lifecycle state of a download.
public enum DownloadState: Hashable, Codable, Sendable {

    case queued
    case downloading
    case paused(DownloadPauseReason)
    case failed(message: String)
    case completed
    case removedFromServer
}

/// A subtitle file saved next to the media.
public struct SidecarSubtitle: Hashable, Codable, Sendable {

    public var streamIndex: Int
    public var language: String?
    public var title: String?
    public var codec: String
    public var relativePath: String
    public var isForced: Bool
    public var isDefault: Bool

    public init(
        streamIndex: Int,
        language: String? = nil,
        title: String? = nil,
        codec: String,
        relativePath: String,
        isForced: Bool = false,
        isDefault: Bool = false
    ) {
        self.streamIndex = streamIndex
        self.language = language
        self.title = title
        self.codec = codec
        self.relativePath = relativePath
        self.isForced = isForced
        self.isDefault = isDefault
    }
}

/// Persisted description of one download.
public struct DownloadRecord: Identifiable, Codable, Sendable, Equatable {

    public var id: DownloadKey
    public var quality: DownloadQuality
    public var state: DownloadState
    public var bytesExpected: Int64?
    public var bytesReceived: Int64
    public var attempt: Int
    public var nextRetryAt: Date?
    public var createdAt: Date
    public var completedAt: Date?
    public var mediaRelativePath: String?
    public var sidecars: [SidecarSubtitle]
    public var artworkRelativePaths: [String: String]
    public var audioStreamIndex: Int?
    public var mediaSourceID: String?

    public var title: String
    public var seriesID: String?
    public var seriesName: String?
    public var seasonID: String?
    public var seasonNumber: Int?
    public var episodeNumber: Int?
    public var runtimeSeconds: Double?

    /// Opaque encoded item, owned by the app.
    public var itemSnapshot: Data
    /// Opaque encoded media source, owned by the app.
    public var mediaSourceSnapshot: Data?
    /// Queued by auto-download (Phase 2), so auto-download may delete it once watched. Nil in manifests
    /// written before Phase 2, which means a manual download.
    public var isAutomatic: Bool?

    public init(
        id: DownloadKey,
        quality: DownloadQuality,
        state: DownloadState = .queued,
        bytesExpected: Int64? = nil,
        bytesReceived: Int64 = 0,
        attempt: Int = 0,
        nextRetryAt: Date? = nil,
        createdAt: Date,
        completedAt: Date? = nil,
        mediaRelativePath: String? = nil,
        sidecars: [SidecarSubtitle] = [],
        artworkRelativePaths: [String: String] = [:],
        audioStreamIndex: Int? = nil,
        mediaSourceID: String? = nil,
        title: String,
        seriesID: String? = nil,
        seriesName: String? = nil,
        seasonID: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        runtimeSeconds: Double? = nil,
        itemSnapshot: Data,
        mediaSourceSnapshot: Data? = nil,
        isAutomatic: Bool? = nil
    ) {
        self.id = id
        self.quality = quality
        self.state = state
        self.bytesExpected = bytesExpected
        self.bytesReceived = bytesReceived
        self.attempt = attempt
        self.nextRetryAt = nextRetryAt
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.mediaRelativePath = mediaRelativePath
        self.sidecars = sidecars
        self.artworkRelativePaths = artworkRelativePaths
        self.audioStreamIndex = audioStreamIndex
        self.mediaSourceID = mediaSourceID
        self.title = title
        self.seriesID = seriesID
        self.seriesName = seriesName
        self.seasonID = seasonID
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.runtimeSeconds = runtimeSeconds
        self.itemSnapshot = itemSnapshot
        self.mediaSourceSnapshot = mediaSourceSnapshot
        self.isAutomatic = isAutomatic
    }

    /// Progress from 0 to 1, or nil when the total size is unknown.
    public var fractionCompleted: Double? {
        if state == .completed {
            return 1
        }
        guard let bytesExpected, bytesExpected > 0 else { return nil }

        return min(1, max(0, Double(bytesReceived) / Double(bytesExpected)))
    }
}
