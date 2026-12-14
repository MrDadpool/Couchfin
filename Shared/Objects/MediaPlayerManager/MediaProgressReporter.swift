//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import Foundation
import Get
import JellyfinAPI
import Logging

/// Couchfin: playback progress sinks. The server reporter is the default; local files use their own store.
@MainActor
protocol MediaProgressReporting: AnyObject {

    var mediaSession: MediaSession? { get set }

    func start(_ item: MediaPlayerItem)
    func stop()
    func reportNow()
}

@MainActor
final class MediaProgressReporter: MediaProgressReporting {

    private let userSession: UserSession
    private let reportQueue: MediaPlaybackReportQueue

    private var item: MediaPlayerItem?
    private let logger = Logger.couchfin()
    weak var mediaSession: MediaSession?
    private var pendingProgressID: UUID?
    private let timer = PokeIntervalTimer()

    private var cancellables = Set<AnyCancellable>()

    init(userSession: UserSession, reportQueue: MediaPlaybackReportQueue) {
        self.userSession = userSession
        self.reportQueue = reportQueue
    }

    func start(_ item: MediaPlayerItem) {
        stop()

        self.item = item
        report(isStart: true)

        timer.sink { [weak self] in
            self?.report()
            self?.timer.poke()
        }
        .store(in: &cancellables)

        // Couchfin: save the exact position before the app can be suspended or killed.
        Notifications[.applicationWillResignActive]
            .publisher
            .sink { [weak self] _ in
                self?.reportNow()
            }
            .store(in: &cancellables)

        timer.poke()
    }

    /// Couchfin: report the current position right away (pause, finished seek, app leaving the foreground)
    /// so resume does not lose up to one timer interval.
    func reportNow() {
        guard item != nil else { return }

        report(isImmediate: true)
        timer.poke()
    }

    func stop() {
        timer.stop()
        cancellables.removeAll()
        pendingProgressID = nil

        guard let item else { return }

        self.item = nil

        var info = PlaybackStopInfo()
        info.itemID = item.baseItem.id
        info.liveStreamID = item.mediaSource.liveStreamID
        info.mediaSourceID = item.mediaSource.id
        info.playSessionID = item.playSessionID
        info.positionTicks = mediaSession?.observedSeconds.ticks
        info.sessionID = item.playSessionID

        enqueue(Paths.reportPlaybackStopped(info))

        // Couchfin: stopping in the end credits counts as watched. The server only marks it past 90%.
        if !item.baseItem.isLiveStream,
           let itemID = item.baseItem.id,
           let position = mediaSession?.observedSeconds,
           PlayedNearEnd.isPlayed(
               position: position.seconds,
               runtime: (mediaSession?.duration ?? item.baseItem.runtime)?.seconds
           ) {
            markPlayed(itemID: itemID)
        }
    }

    private func markPlayed(itemID: String) {
        #if DEBUG
        guard Defaults[.sendProgressReports] else { return }

        #endif

        let client = userSession.client
        let request = Paths.markPlayedItem(itemID: itemID, userID: userSession.user.id)

        // Queued after the stop report, so the server's stop handling cannot undo it.
        reportQueue.enqueue { [logger] in
            do {
                _ = try await client.send(request)
                logger.info("Marked played with 5 minutes or less left")
            } catch {
                logger.warning("Unable to mark played: \(error.localizedDescription)")
            }
        }
    }

    private func report(isStart: Bool = false, isImmediate: Bool = false) {
        guard let item else { return }

        var info = PlaybackStateInfo()
        info.audioStreamIndex = item.selectedAudioStreamIndex
        info.isPaused = mediaSession?.playbackRequestStatus == .paused
        info.itemID = item.baseItem.id
        info.liveStreamID = item.mediaSource.liveStreamID
        info.mediaSourceID = item.mediaSource.id
        info.playSessionID = item.playSessionID
        info.positionTicks = mediaSession?.observedSeconds.ticks
        info.sessionID = item.playSessionID
        info.subtitleStreamIndex = item.selectedSubtitleStreamIndex ?? -1

        let report = PlaybackStateReport(info: info, secondarySubtitleStreamIndex: item.selectedSecondarySubtitleStreamIndex ?? -1)
        // Immediate reports skip the in-flight de-duplication so a newer position is never dropped.
        enqueue(report.request(isStart: isStart), isProgress: !isStart && !isImmediate)
    }

    /// Releases an opened live stream when resolution is discarded before playback starts.
    static func discard(_ item: MediaPlayerItem, session: UserSession?) async {
        guard let liveStreamID = item.mediaSource.liveStreamID, let session else { return }

        let client = session.client

        await Task {
            _ = try? await client.send(Paths.closeLiveStream(liveStreamID: liveStreamID))
        }.value
    }

    private func enqueue(_ request: Get.Request<Void>, isProgress: Bool = false) {
        #if DEBUG
        guard Defaults[.sendProgressReports] else { return }

        #endif

        let progressID: UUID?

        if isProgress {
            guard pendingProgressID == nil else { return }

            progressID = UUID()
            pendingProgressID = progressID
        } else {
            progressID = nil
        }

        let client = userSession.client

        reportQueue.enqueue { [weak self, logger] in
            if let progressID {
                // Stopping or replacing playback invalidates queued progress reports.
                guard self?.pendingProgressID == progressID else { return }
            }

            defer {
                if let progressID, self?.pendingProgressID == progressID {
                    self?.pendingProgressID = nil
                }
            }

            do {
                _ = try await client.send(request)
            } catch {
                logger.warning("Unable to report playback: \(error.localizedDescription)")
            }
        }
    }
}

/// Couchfin: an item stopped with 5 minutes or less left counts as played, so end credits do not leave it
/// in Continue Watching. At least half must have played, so a short item is not marked as soon as it starts.
enum PlayedNearEnd {

    static let remainingSeconds: Double = 300

    static func isPlayed(position: Double, runtime: Double?) -> Bool {
        guard let runtime, runtime > 0, position > 0 else { return false }

        return runtime - position <= remainingSeconds && position >= runtime / 2
    }
}

/// Adds the secondary subtitle index missing from the Swift SDK.
/// Servers that ignore this field can still use the primary index.
struct PlaybackStateReport: Encodable {

    let info: PlaybackStateInfo
    let secondarySubtitleStreamIndex: Int

    private enum CodingKeys: String, CodingKey {

        case secondarySubtitleStreamIndex = "SecondarySubtitleStreamIndex"
    }

    func encode(to encoder: Encoder) throws {
        try info.encode(to: encoder)

        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(secondarySubtitleStreamIndex, forKey: .secondarySubtitleStreamIndex)
    }

    func request(isStart: Bool) -> Get.Request<Void> {
        var request = isStart ? Paths.reportPlaybackStart(info) : Paths.reportPlaybackProgress(info)
        request.body = self

        return request
    }
}

/// Keeps stop/start reports ordered across sessions for the lifetime of the manager.
@MainActor
final class MediaPlaybackReportQueue {

    private var task: Task<Void, Never>?

    func enqueue(_ report: @escaping @MainActor () async -> Void) {
        let previous = task

        task = Task {
            await previous?.value
            await report()
        }
    }
}
