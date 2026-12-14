//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import BackgroundTasks
import CouchfinKit
import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import UIKit

/// Couchfin: auto-download (Phase 2). Keeps the next unwatched episodes of chosen shows downloaded, and deletes
/// watched ones it downloaded when the show's rule says so.
///
/// Runs when the server becomes reachable, a few seconds after playback stops (the server has marked the episode
/// watched by then), when the app comes back to the foreground, and in a background app refresh.
@MainActor
final class AutoDownloadManager: ObservableObject {

    static let shared = AutoDownloadManager()
    nonisolated static let refreshTaskIdentifier = "com.dadmadeanapp.couchfin.autodownload.refresh"

    /// The signed-in user's rules, by series ID.
    @Published
    private(set) var rules: [String: AutoDownloadRule] = [:]

    private let logger = Logger.couchfin()
    private var stores: [DownloadManager.Owner: AutoDownloadRuleStore] = [:]
    private var loadedOwner: DownloadManager.Owner?
    private var runTask: Task<Void, Never>?
    private var scheduledRun: Task<Void, Never>?

    private init() {}

    private var manager: DownloadManager {
        Container.shared.downloadManager()
    }

    private func store(for owner: DownloadManager.Owner) -> AutoDownloadRuleStore {
        if let store = stores[owner] {
            return store
        }

        let url = manager.userFolder(for: owner).appending(path: "autodownload.json", directoryHint: .notDirectory)
        let store = AutoDownloadRuleStore(fileURL: url)
        stores[owner] = store
        return store
    }

    /// Loads the signed-in user's rules into `rules`.
    func loadRules() async {
        guard let owner = manager.currentOwner else {
            rules = [:]
            loadedOwner = nil
            return
        }

        let all = await store(for: owner).all()
        loadedOwner = owner
        rules = Dictionary(all.map { ($0.seriesID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func rule(seriesID: String) -> AutoDownloadRule? {
        guard loadedOwner == manager.currentOwner else { return nil }

        return rules[seriesID]
    }

    /// Saves a show's rule and applies it right away.
    func save(_ rule: AutoDownloadRule) {
        guard let owner = manager.currentOwner else { return }

        rules[rule.seriesID] = rule
        Task {
            try? await store(for: owner).save(rule)
            run(reason: "rule changed", onlySeriesID: rule.seriesID)
        }
    }

    // MARK: Running

    /// Runs after a short delay, so several triggers close together run once.
    func scheduleRun(reason: String, after delay: Duration = .seconds(5)) {
        scheduledRun?.cancel()
        scheduledRun = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }

            self?.run(reason: reason)
        }
    }

    /// Plans and applies every enabled rule of the signed-in user.
    @discardableResult
    func run(reason: String, onlySeriesID: String? = nil) -> Task<Void, Never>? {
        guard runTask == nil else { return runTask }
        guard let session = Container.shared.currentUserSession(), let owner = manager.currentOwner else { return nil }

        if OfflineStatus.shared.isOffline == true {
            return nil
        }

        if Defaults[.Downloads.autoDownloadChargingOnly], !Self.isCharging {
            logger.info("Auto-download waiting for charging (\(reason))")
            return nil
        }

        let task = Task { [weak self] in
            guard let self else { return }

            defer { runTask = nil }

            let all = await store(for: owner).all()
            if loadedOwner == owner || loadedOwner == nil {
                loadedOwner = owner
                rules = Dictionary(all.map { ($0.seriesID, $0) }, uniquingKeysWith: { first, _ in first })
            }

            for rule in all where rule.isEnabled && (onlySeriesID == nil || rule.seriesID == onlySeriesID) {
                guard !Task.isCancelled else { return }

                await apply(rule, session: session, owner: owner)
            }
        }
        runTask = task
        logger.info("Auto-download run (\(reason))")
        return task
    }

    private func apply(_ rule: AutoDownloadRule, session: UserSession, owner: DownloadManager.Owner) async {
        var parameters = Paths.GetEpisodesParameters()
        parameters.userID = session.user.id
        parameters.fields = [.mediaSources, .mediaStreams]
        parameters.isMissing = false
        parameters.enableUserData = true

        guard let items = try? await session.client
            .send(Paths.getEpisodes(seriesID: rule.seriesID, parameters: parameters))
            .value
            .items
        else {
            logger.info("Auto-download could not load episodes", metadata: ["series": .string(rule.seriesName)])
            return
        }

        let playable = items.filter { $0.id != nil && $0.mediaSources?.isNotEmpty == true }
        let episodes = playable.map { item in
            AutoDownloadEpisode(
                itemID: item.id ?? "",
                seasonNumber: item.parentIndexNumber,
                episodeNumber: item.indexNumber,
                isPlayed: item.userData?.isPlayed == true,
                lastPlayedDate: item.userData?.lastPlayedDate,
                estimatedBytes: rule.quality.estimatedBytes(
                    runtimeSeconds: item.runtime.map { Double($0.components.seconds) },
                    originalSize: item.mediaSources?.first?.size.map(Int64.init)
                )
            )
        }

        let allRecords = manager.records(for: owner)
        let capGB = Defaults[.Downloads.autoDownloadStorageCapGB]
        let limits = AutoDownloadLimits(
            storageCapBytes: capGB > 0 ? Int64(capGB) * 1_000_000_000 : nil,
            usedBytes: allRecords.reduce(0) { $0 + ($1.bytesExpected ?? $1.bytesReceived) },
            freeBytes: manager.conditions.freeBytes,
            minimumFreeBytes: StoragePolicy().reserveBytes
        )

        let actions = AutoDownloadPlanner.plan(
            rule: rule,
            episodes: episodes,
            records: allRecords.filter { $0.seriesID == rule.seriesID },
            limits: limits,
            now: .now
        )

        let itemsByID = Dictionary(playable.map { ($0.id ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        let preferences = MediaPlaybackPreferences.current
        var queued = 0
        var deleted = 0

        for action in actions {
            switch action {
            case let .delete(key):
                manager.delete(key)
                deleted += 1

            case let .enqueue(itemID):
                guard let item = itemsByID[itemID], let mediaSource = item.mediaSources?.first else { continue }

                let audio: Int? = if case .transcoded = rule.quality {
                    preferences.selection(in: mediaSource).audio
                } else {
                    nil
                }

                do {
                    try manager.enqueue(
                        item: item,
                        mediaSource: mediaSource,
                        quality: rule.quality,
                        audioStreamIndex: audio,
                        userSession: session,
                        isAutomatic: true
                    )
                    queued += 1
                } catch {
                    logger.error("Auto-download could not queue \(itemID): \(error.localizedDescription)")
                }
            }
        }

        logger.info(
            "Auto-download applied",
            metadata: [
                "series": .string(rule.seriesName),
                "queued": .stringConvertible(queued),
                "deleted": .stringConvertible(deleted),
            ]
        )
    }

    private static var isCharging: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        return state == .charging || state == .full
    }

    // MARK: Background refresh

    /// Call once at launch, before the app finishes launching.
    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskIdentifier, using: .main) { task in
            MainActor.assumeIsolated {
                handleBackgroundRefresh(task)
            }
        }
    }

    /// Asks for a background app refresh in a few hours. The system decides when it actually runs.
    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskIdentifier)
        request.earliestBeginDate = .now.addingTimeInterval(4 * 3600)
        Task {
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } catch {
                Logger.couchfin().info("Auto-download background refresh not scheduled: \(error.localizedDescription)")
            }
        }
    }

    private static func handleBackgroundRefresh(_ task: BGTask) {
        scheduleBackgroundRefresh()

        let work = Task { @MainActor in
            // A background launch has no UI, so restore the signed-in session here. Never `start()`: that
            // signs out when the database or keychain is not readable yet, and the app then opened to the
            // user list instead of the last server.
            guard await Container.shared.userSessionManager().startForBackgroundLaunch() else {
                task.setTaskCompleted(success: true)
                return
            }

            await shared.run(reason: "background refresh")?.value
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
}
