//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import CouchfinKit
import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import Network

extension Container {

    var downloadManager: Factory<DownloadManager> {
        self { MainActor.assumeIsolated { DownloadManager() } }.singleton
    }
}

/// Couchfin: offline downloads. Owns the background `URLSession`, the per-user download queues
/// (`CouchfinKit.DownloadQueue`) and their manifests on disk. Media files download in the background;
/// subtitle sidecars and artwork are fetched alongside while the app runs.
@MainActor
final class DownloadManager: ObservableObject {

    static let sessionIdentifier = "com.dadmadeanapp.couchfin.downloads"

    struct Owner: Hashable {

        let serverID: String
        let userID: String
    }

    @Published
    private(set) var queues: [Owner: DownloadQueue] = [:]
    @Published
    private(set) var conditions = DownloadConditions(
        isOnline: true,
        isExpensiveNetwork: false,
        cellularAllowed: false,
        isConstrained: false,
        freeBytes: .max
    )

    let rootURL: URL

    private let store: DownloadStore
    private let delegate: DownloadSessionDelegate
    private let logger = Logger.couchfin()
    private let pathMonitor = NWPathMonitor()
    private var path: NWPath?

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        // Per-request flags decide cellular use; the session itself allows it.
        configuration.allowsCellularAccess = true
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }()

    private var activeTasks: [DownloadKey: URLSessionDownloadTask] = [:]
    private var lastProgressPublish: [DownloadKey: (date: Date, fraction: Double)] = [:]
    private var lastStorageCheck: [DownloadKey: Int64] = [:]
    private var pendingSaves: Set<Owner> = []
    private var saveTask: Task<Void, Never>?
    private var saveChain: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var backgroundCompletionHandler: (() -> Void)?
    private var isLoaded = false
    private var cancellables = Set<AnyCancellable>()

    init() {
        let rootURL = URL.applicationSupportDirectory
            .appending(path: "Couchfin", directoryHint: .isDirectory)
            .appending(path: "Downloads", directoryHint: .isDirectory)

        self.rootURL = rootURL
        self.store = DownloadStore(rootURL: rootURL)
        self.delegate = DownloadSessionDelegate(rootURL: rootURL)

        delegate.handler = { [weak self] event in
            self?.handle(event)
        }

        Defaults.publisher(Defaults.Keys.Downloads.allowCellular)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshConditions() }
            }
            .store(in: &cancellables)

        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.path = path
                self?.refreshConditions()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.dadmadeanapp.couchfin.downloads.path"))

        Task {
            await load()
        }
    }

    // MARK: Lookup

    var currentOwner: Owner? {
        guard let session = Container.shared.currentUserSession() else { return nil }

        return Owner(serverID: session.server.id, userID: session.user.id)
    }

    func records(for owner: Owner?) -> [DownloadRecord] {
        guard let owner else { return [] }

        return queues[owner]?.records ?? []
    }

    func record(itemID: String, owner: Owner? = nil) -> DownloadRecord? {
        guard let owner = owner ?? currentOwner else { return nil }

        return queues[owner]?[DownloadKey(serverID: owner.serverID, userID: owner.userID, itemID: itemID)]
    }

    /// Why queued downloads are not starting right now, if anything blocks them.
    var blockingReason: DownloadPauseReason? {
        DownloadQueue().blockingReason(conditions: conditions)
    }

    func userFolder(for owner: Owner) -> URL {
        rootURL
            .appending(path: owner.serverID, directoryHint: .isDirectory)
            .appending(path: owner.userID, directoryHint: .isDirectory)
    }

    /// The downloaded media file of a finished record, also once the server no longer has the item.
    func mediaURL(for record: DownloadRecord) -> URL? {
        guard record.isPlayable, let relativePath = record.mediaRelativePath, let url = contained(
            fileURL(for: record, relativePath: relativePath),
            in: record
        ) else { return nil }

        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileURL(for record: DownloadRecord, relativePath: String) -> URL {
        userFolder(for: Owner(serverID: record.id.serverID, userID: record.id.userID))
            .appending(path: relativePath, directoryHint: .notDirectory)
    }

    /// `url` if it lies inside the record's user folder; manifest paths are never trusted to stay inside.
    func contained(_ url: URL, in record: DownloadRecord) -> URL? {
        guard record.id.isSafeForPaths else { return nil }

        let folder = userFolder(for: Owner(serverID: record.id.serverID, userID: record.id.userID)).standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/") ? url : nil
    }

    func usedBytes(for owner: Owner) async -> Int64 {
        await store.usedBytes(serverID: owner.serverID, userID: owner.userID)
    }

    // MARK: Server refresh

    /// Updates the signed-in user's downloads from the server: watched state and position for each item, and
    /// items the server no longer has are marked as removed (their files still play). Does nothing if the
    /// server can't be reached.
    func refreshFromServer() {
        guard let session = Container.shared.currentUserSession(), let owner = currentOwner else { return }

        let records = records(for: owner)
        guard records.isNotEmpty else { return }

        let client = session.client
        let userID = session.user.id
        let ids = records.map(\.id.itemID)

        Task { [weak self] in
            var found: [String: BaseItemDto] = [:]

            for start in stride(from: 0, to: ids.count, by: 100) {
                var parameters = Paths.GetItemsParameters()
                parameters.userID = userID
                parameters.ids = Array(ids[start ..< min(start + 100, ids.count)])
                parameters.enableUserData = true

                guard let response = try? await client.send(Paths.getItems(parameters: parameters)) else { return }

                for item in response.value.items ?? [] {
                    if let id = item.id {
                        found[id] = item
                    }
                }
            }

            guard let self else { return }

            let progress = DownloadPlayback.progressStore(for: owner)
            var removed = 0

            for record in records {
                let key = record.id

                guard let item = found[key.itemID] else {
                    mutate(key) { $0.markRemovedFromServer(key) }
                    removed += 1
                    continue
                }

                // Keep the saved details; only the watched state changes.
                guard let userData = item.userData,
                      var snapshot = try? JSONDecoder().decode(BaseItemDto.self, from: record.itemSnapshot)
                else { continue }

                snapshot.userData = userData
                if let data = try? JSONEncoder().encode(snapshot), data != record.itemSnapshot {
                    mutate(key) { $0.updateMetadata(key) { $0.itemSnapshot = data } }
                }

                try? await progress.applyServer(
                    itemID: key.itemID,
                    position: userData.playbackPositionTicks.map { Duration.ticks($0).seconds } ?? 0,
                    isPlayed: userData.isPlayed ?? false,
                    lastPlayed: userData.lastPlayedDate
                )
            }

            logger.info(
                "Refreshed downloads from the server",
                metadata: ["found": .stringConvertible(found.count), "removed": .stringConvertible(removed)]
            )
        }
    }

    // MARK: Actions

    enum DownloadError: LocalizedError {

        case notSignedIn
        case missingItem

        var errorDescription: String? {
            switch self {
            case .notSignedIn: L10n.downloadErrorNotSignedIn
            case .missingItem: L10n.downloadErrorMissingItem
            }
        }
    }

    /// Queues a movie or episode for download with the chosen quality and audio track.
    func enqueue(
        item: BaseItemDto,
        mediaSource: MediaSourceInfo,
        quality: DownloadQuality,
        audioStreamIndex: Int?,
        userSession: UserSession,
        isAutomatic: Bool = false
    ) throws {
        guard let itemID = item.id else { throw DownloadError.missingItem }

        let owner = Owner(serverID: userSession.server.id, userID: userSession.user.id)
        let key = DownloadKey(serverID: owner.serverID, userID: owner.userID, itemID: itemID)
        // IDs come from the server and become folder names.
        guard key.isSafeForPaths else { throw DownloadError.missingItem }

        let runtimeSeconds = item.runtime.map { Double($0.components.seconds) }

        let record = try DownloadRecord(
            id: key,
            quality: quality,
            bytesExpected: quality.estimatedBytes(runtimeSeconds: runtimeSeconds, originalSize: mediaSource.size.map(Int64.init)),
            createdAt: .now,
            audioStreamIndex: audioStreamIndex,
            mediaSourceID: mediaSource.id,
            title: item.displayTitle,
            seriesID: item.seriesID,
            seriesName: item.seriesName,
            seasonID: item.seasonID,
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
            runtimeSeconds: runtimeSeconds,
            itemSnapshot: JSONEncoder().encode(item),
            mediaSourceSnapshot: JSONEncoder().encode(mediaSource),
            isAutomatic: isAutomatic ? true : nil
        )

        var queue = queues[owner] ?? DownloadQueue()
        guard queue.enqueue(record) else { return }

        queues[owner] = queue
        save(owner, immediately: true)
        logger.info("Queued download \(record.title) (\(quality))")

        fetchExtras(for: record, item: item, mediaSource: mediaSource)
        pump()
    }

    func pause(_ key: DownloadKey) {
        cancelTask(for: key, keepResumeData: true)
        mutate(key) { $0.pause(key, reason: .user) }
    }

    func resume(_ key: DownloadKey) {
        mutate(key) { $0.resume(key) }
        pump()
    }

    /// Cancels a download in progress or deletes a finished one, with all its files.
    func delete(_ key: DownloadKey) {
        cancelTask(for: key, keepResumeData: false)

        let owner = Owner(serverID: key.serverID, userID: key.userID)
        var queue = queues[owner] ?? DownloadQueue()
        queue.remove(key)
        queues[owner] = queue
        save(owner, immediately: true)

        Task {
            try? await store.deleteItemFiles(for: key)
            refreshConditions()
        }
    }

    func deleteAll(for owner: Owner) {
        for record in records(for: owner) {
            delete(record.id)
        }
    }

    func setBackgroundCompletionHandler(_ handler: @escaping () -> Void) {
        backgroundCompletionHandler = handler
        // Touch the session so URLSession reconnects and delivers the pending events.
        _ = session
    }

    // MARK: Loading

    private func load() async {
        for folder in await store.allUserFolders() {
            let owner = Owner(serverID: folder.serverID, userID: folder.userID)

            do {
                let records = try await store.load(serverID: owner.serverID, userID: owner.userID)
                queues[owner] = DownloadQueue(records: records)
            } catch {
                // A corrupt manifest is left in place (never deleted); its downloads stay hidden.
                logger.error("Could not read downloads for \(owner.userID): \(error.localizedDescription)")
            }
        }

        isLoaded = true
        await relinkTasks()
        refreshConditions()
    }

    /// Matches background tasks that survived a relaunch to their records.
    private func relinkTasks() async {
        let tasks = await session.allTasks
        var relinked: Set<DownloadKey> = []

        for task in tasks {
            guard let downloadTask = task as? URLSessionDownloadTask,
                  let tag = DownloadTaskTag(task.taskDescription),
                  let record = queues[Owner(serverID: tag.key.serverID, userID: tag.key.userID)]?[tag.key]
            else {
                task.cancel()
                continue
            }

            switch record.state {
            case .queued, .downloading:
                activeTasks[tag.key] = downloadTask
                relinked.insert(tag.key)
                if case .queued = record.state {
                    mutate(tag.key) { $0.markStarted(tag.key) }
                }

            default:
                task.cancel()
            }
        }

        // Downloads the system dropped while the app was gone go back in the queue.
        for (owner, queue) in queues {
            for record in queue.records where record.state == .downloading && !relinked.contains(record.id) {
                var queue = queues[owner] ?? queue
                queue.pause(record.id, reason: .user)
                queue.resume(record.id)
                queues[owner] = queue
                save(owner, immediately: true)
            }
        }
    }

    // MARK: Conditions

    private func refreshConditions() {
        let freeBytes = (try? rootURL.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage) ?? nil

        let newConditions = DownloadConditions(
            isOnline: path.map { $0.status == .satisfied } ?? true,
            isExpensiveNetwork: path?.isExpensive ?? false,
            cellularAllowed: Defaults[.Downloads.allowCellular],
            isConstrained: path?.isConstrained ?? false,
            freeBytes: freeBytes ?? .max
        )

        if newConditions != conditions {
            // Back online: send positions saved while offline.
            if newConditions.isOnline, !conditions.isOnline {
                DownloadPlayback.syncProgress()
            }
            conditions = newConditions
        }

        guard isLoaded else { return }

        // On cellular with cellular off: stop running downloads (resumable) until Wi-Fi returns.
        if blockingReason == .waitingForWiFi {
            for key in activeTasks.keys {
                cancelTask(for: key, keepResumeData: true)
            }
            forEachQueue { $0.pauseAll(reason: .waitingForWiFi) }
        } else {
            forEachQueue { $0.resumeAll(reason: .waitingForWiFi) }
        }

        // Space came back (a download was deleted): retry the ones that paused for it.
        if blockingReason != .lowStorage {
            forEachQueue { $0.resumeAll(reason: .lowStorage) }
        }

        pump()
    }

    private func forEachQueue(_ body: (inout DownloadQueue) -> [DownloadKey]) {
        for owner in queues.keys {
            guard var queue = queues[owner] else { continue }

            if body(&queue).isNotEmpty {
                queues[owner] = queue
                save(owner, immediately: true)
            }
        }
    }

    // MARK: Starting

    /// Starts every download the queues allow under the current conditions.
    private func pump() {
        guard isLoaded else { return }

        let now = Date.now

        for owner in queues.keys {
            guard let queue = queues[owner] else { continue }

            for key in queue.startable(conditions: conditions, now: now) {
                start(key, owner: owner)
            }
        }

        scheduleRetry()
    }

    private func start(_ key: DownloadKey, owner: Owner) {
        guard activeTasks[key] == nil, key.isSafeForPaths, let record = queues[owner]?[key] else { return }
        guard let server = serverCredentials(for: owner),
              let mediaSource = record.mediaSourceSnapshot.flatMap({ try? JSONDecoder().decode(MediaSourceInfo.self, from: $0) }),
              let request = DownloadRequests.media(
                  itemID: key.itemID,
                  mediaSource: mediaSource,
                  quality: record.quality,
                  audioStreamIndex: record.audioStreamIndex,
                  server: server,
                  allowCellular: conditions.cellularAllowed
              )
        else {
            // Signed out of this user (no token) or no saved server: wait until they sign in again.
            return
        }

        let task: URLSessionDownloadTask
        let resumeURL = resumeDataURL(for: key)

        if case .original = DownloadRequests.effectiveQuality(record.quality, server: server),
           let resumeData = try? Data(contentsOf: resumeURL) {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: request)
        }
        try? FileManager.default.removeItem(at: resumeURL)

        let fallbackExtension: String = switch DownloadRequests.effectiveQuality(record.quality, server: server) {
        case .original: DownloadPathSafety.safeFileExtension(
                mediaSource.container?.split(separator: ",").first.map(String.init),
                fallback: "mkv"
            )

        case .transcoded: "mp4"
        }

        task.taskDescription = DownloadTaskTag(key: key, fallbackExtension: fallbackExtension).encoded
        activeTasks[key] = task
        mutate(key) { $0.markStarted(key) }
        task.resume()
    }

    private func serverCredentials(for owner: Owner) -> DownloadRequests.Server? {
        guard let server = StoredValues[.Server.servers].first(where: { $0.id == owner.serverID }),
              let accessToken = Container.shared.keychainService().get("\(owner.userID)-accessToken"),
              accessToken.isNotEmpty
        else { return nil }

        let url = server.effectiveServerURL
        return DownloadRequests.Server(
            url: url,
            accessToken: accessToken,
            deviceID: CouchfinIdentity.deviceID,
            isPlex: server.isPlex
        )
    }

    private func scheduleRetry() {
        retryTask?.cancel()

        let nextRetry = queues.values
            .flatMap(\.records)
            .compactMap { $0.state == .queued ? $0.nextRetryAt : nil }
            .min()

        guard let nextRetry else { return }

        retryTask = Task { [weak self] in
            let delay = max(nextRetry.timeIntervalSinceNow, 1)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }

            self?.pump()
        }
    }

    // MARK: Session events

    private func handle(_ event: DownloadSessionDelegate.Event) {
        // Every key reaching a file path must be a plain identifier (tags are written here, but check anyway).
        switch event {
        case let .progress(key, _, _), let .finished(key, _), let .failed(key, _, _, _), let .cancelled(key, _):
            guard key.isSafeForPaths else { return }

        case .allEventsDelivered:
            break
        }

        switch event {
        case let .progress(key, received, expected):
            updateProgress(key, received: received, expected: expected)

        case let .finished(key, relativePath):
            activeTasks[key] = nil
            lastProgressPublish[key] = nil
            mutate(key) { $0.markCompleted(key, mediaRelativePath: relativePath, now: .now) }
            logger.info("Download finished: \(key.itemID)")
            refreshConditions()

        case let .failed(key, message, resumeData, statusCode):
            activeTasks[key] = nil
            if let resumeData {
                try? resumeData.write(to: resumeDataURL(for: key), options: .atomic)
            }

            if statusCode == 404 {
                mutate(key) { $0.markRemovedFromServer(key) }
            } else {
                mutate(key) { $0.markFailed(key, message: message, now: .now) }
            }
            logger.error("Download failed: \(key.itemID): \(message)")
            pump()

        case let .cancelled(key, resumeData):
            activeTasks[key] = nil
            let owner = Owner(serverID: key.serverID, userID: key.userID)

            // Cancelled by the system rather than by a pause or delete here: retry it.
            if let record = queues[owner]?[key], case .downloading = record.state {
                if let resumeData {
                    try? resumeData.write(to: resumeDataURL(for: key), options: .atomic)
                }
                mutate(key) { $0.markFailed(key, message: L10n.downloadInterrupted, now: .now) }
                pump()
            }

        case .allEventsDelivered:
            flushSaves()
            backgroundCompletionHandler?()
            backgroundCompletionHandler = nil
        }
    }

    private func updateProgress(_ key: DownloadKey, received: Int64, expected: Int64?) {
        let owner = Owner(serverID: key.serverID, userID: key.userID)
        guard var queue = queues[owner] else { return }

        let total = expected ?? queue[key]?.bytesExpected
        let fraction = total.map { Double(received) / Double(max($0, 1)) } ?? 0
        let now = Date.now

        // Publish at most twice a second or per half percent, so lists do not redraw on every packet.
        if let last = lastProgressPublish[key], now.timeIntervalSince(last.date) < 0.5, abs(fraction - last.fraction) < 0.005 {
            return
        }

        lastProgressPublish[key] = (now, fraction)
        queue.updateProgress(key, received: received, expected: expected)
        queues[owner] = queue
        save(owner, immediately: false)

        checkStorage(key, received: received, expected: total)
    }

    /// Pauses a running download that would leave less than the reserve free.
    private func checkStorage(_ key: DownloadKey, received: Int64, expected: Int64?) {
        // Re-measure free space every 50 MB.
        guard received - (lastStorageCheck[key] ?? 0) >= 50_000_000 else { return }

        lastStorageCheck[key] = received
        refreshFreeSpaceOnly()

        let remaining = max((expected ?? received) - received, 0)
        let reserve = DownloadQueueConfig().storage.reserveBytes

        if conditions.freeBytes - remaining < reserve {
            cancelTask(for: key, keepResumeData: true)
            mutate(key) { $0.pause(key, reason: .lowStorage) }
            logger.info("Paused download \(key.itemID): not enough space")
        }
    }

    private func refreshFreeSpaceOnly() {
        let freeBytes = (try? rootURL.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage) ?? nil

        if let freeBytes, freeBytes != conditions.freeBytes {
            conditions.freeBytes = freeBytes
        }
    }

    private func cancelTask(for key: DownloadKey, keepResumeData: Bool) {
        guard let task = activeTasks.removeValue(forKey: key) else { return }

        lastProgressPublish[key] = nil
        lastStorageCheck[key] = nil

        if keepResumeData {
            let url = resumeDataURL(for: key)
            task.cancel { data in
                guard let data else { return }

                try? data.write(to: url, options: .atomic)
            }
        } else {
            task.cancel()
        }
    }

    private func resumeDataURL(for key: DownloadKey) -> URL {
        userFolder(for: Owner(serverID: key.serverID, userID: key.userID))
            .appending(path: key.itemID, directoryHint: .isDirectory)
            .appending(path: "resume.data", directoryHint: .notDirectory)
    }

    // MARK: Subtitles and artwork

    /// Saves text subtitle sidecars and artwork next to the media file. Small files, so a regular
    /// session while the app runs; a failure here never fails the download.
    private func fetchExtras(for record: DownloadRecord, item: BaseItemDto, mediaSource: MediaSourceInfo) {
        let owner = Owner(serverID: record.id.serverID, userID: record.id.userID)
        guard let server = serverCredentials(for: owner) else { return }

        let key = record.id
        let itemID = key.itemID
        let streams = DownloadRequests.sidecarStreams(
            in: mediaSource,
            quality: DownloadRequests.effectiveQuality(record.quality, server: server)
        )
        let imageIDs: [(name: String, id: String, tag: String?)] = [("primary", itemID, item.imageTags?["Primary"])]
            + (item.seriesID.map { [("series", $0, item.seriesPrimaryImageTag)] } ?? [])

        Task { [weak self, store] in
            guard let directory = try? await store.itemDirectory(for: key) else { return }

            var sidecars: [SidecarSubtitle] = []
            var artwork: [String: String] = [:]

            if let mediaSourceID = mediaSource.id {
                for stream in streams {
                    guard let index = stream.index,
                          let request = DownloadRequests.subtitle(
                              itemID: itemID,
                              mediaSourceID: mediaSourceID,
                              stream: stream,
                              server: server
                          ),
                          let (data, response) = try? await URLSession.shared.data(for: request),
                          (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) == true
                    else { continue }

                    let fileName = "subtitle-\(index).\(DownloadRequests.sidecarFormat(for: stream))"
                    guard (try? data.write(to: directory.appending(path: fileName), options: .atomic)) != nil else { continue }

                    sidecars.append(SidecarSubtitle(
                        streamIndex: index,
                        language: stream.language,
                        title: stream.displayTitle,
                        codec: DownloadRequests.sidecarFormat(for: stream),
                        relativePath: "\(itemID)/\(fileName)",
                        isForced: stream.isForced == true,
                        isDefault: stream.isDefault == true
                    ))
                }
            }

            for image in imageIDs {
                guard let request = DownloadRequests.image(itemID: image.id, tag: image.tag, server: server),
                      let (data, response) = try? await URLSession.shared.data(for: request),
                      (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) == true
                else { continue }

                let fileName = "\(image.name).jpg"
                guard (try? data.write(to: directory.appending(path: fileName), options: .atomic)) != nil else { continue }

                artwork[image.name] = "\(itemID)/\(fileName)"
            }

            guard let self else { return }

            mutate(key) { queue in
                queue.updateMetadata(key) {
                    $0.sidecars = sidecars
                    $0.artworkRelativePaths = artwork
                }
            }
        }
    }

    // MARK: State and saving

    private func mutate(_ key: DownloadKey, _ body: (inout DownloadQueue) -> Bool) {
        let owner = Owner(serverID: key.serverID, userID: key.userID)
        guard var queue = queues[owner] else { return }

        if body(&queue) {
            queues[owner] = queue
            save(owner, immediately: true)
        }
    }

    /// Writes the owner's manifest now, or within 5 s for progress-only changes.
    private func save(_ owner: Owner, immediately: Bool) {
        pendingSaves.insert(owner)

        if immediately {
            flushSaves()
            return
        }

        guard saveTask == nil else { return }

        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.flushSaves()
        }
    }

    private func flushSaves() {
        saveTask?.cancel()
        saveTask = nil

        let owners = pendingSaves
        pendingSaves.removeAll()

        guard owners.isNotEmpty else { return }

        let snapshots = owners.map { ($0, queues[$0]?.records ?? []) }
        let previous = saveChain

        // Chained, so writes land in the order they were made.
        saveChain = Task { [store, logger] in
            await previous?.value

            for (owner, records) in snapshots {
                do {
                    try await store.save(records, serverID: owner.serverID, userID: owner.userID)
                } catch {
                    logger.error("Could not save downloads: \(error.localizedDescription)")
                }
            }
        }
    }
}
