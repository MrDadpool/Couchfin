//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Logging
import SwiftData
import UserNotifications

/// Couchfin: the tracked-shows store, refresh and release notifications.
///
/// iCloud: the container uses CloudKit when the app has the iCloud capability (container
/// `iCloud.com.dadmadeanapp.couchfin`) and stays on this device until then. Nothing else changes when it is added.
@MainActor
final class TrackingStore {

    static let shared = TrackingStore()

    /// Not tied to the main actor, so navigation routes can hand it to their views.
    nonisolated static let container: ModelContainer = makeContainer()

    var container: ModelContainer {
        Self.container
    }

    private let logger = Logger.couchfin()

    /// Shows are re-read from their catalog at most this often, unless asked.
    private let refreshInterval: TimeInterval = 6 * 60 * 60

    private var isRefreshing = false

    private init() {}

    private nonisolated static func makeContainer() -> ModelContainer {
        let configuration = ModelConfiguration(
            "Tracking",
            schema: Schema([TrackedShow.self]),
            cloudKitDatabase: .automatic
        )

        do {
            return try ModelContainer(for: TrackedShow.self, configurations: configuration)
        } catch {
            // A store that cannot open must not stop the app: keep tracking in memory for this launch.
            Logger.couchfin().error("Tracking store failed to open: \(error.localizedDescription)")
            return try! ModelContainer(
                for: TrackedShow.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
        }
    }

    var context: ModelContext {
        container.mainContext
    }

    // MARK: Lists

    func trackedShow(key: String) -> TrackedShow? {
        let descriptor = FetchDescriptor<TrackedShow>(predicate: #Predicate { $0.key == key })
        return try? context.fetch(descriptor).first
    }

    @discardableResult
    func track(_ show: CatalogShow, in list: TrackingList) -> TrackedShow {
        if let existing = trackedShow(key: show.key) {
            existing.list = list
            existing.apply(show)
            save()
            scheduleNotification(for: existing)
            return existing
        }

        let tracked = TrackedShow(show, list: list)
        context.insert(tracked)
        save()
        logger.info("Tracking \(show.title) (\(show.key)) in \(list.rawValue)")

        Task {
            await requestNotificationPermissionIfNeeded()
            scheduleNotification(for: tracked)
        }

        return tracked
    }

    func remove(_ show: TrackedShow) {
        cancelNotification(key: show.key)
        context.delete(show)
        save()
    }

    func save() {
        do {
            try context.save()
        } catch {
            logger.error("Could not save tracking: \(error.localizedDescription)")
        }
    }

    // MARK: Refresh

    /// Re-reads air dates and episode counts; merges copies of one show that arrived from two devices.
    func refreshAll(force: Bool = false) async {
        guard !isRefreshing else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        mergeDuplicates()

        let shows = (try? context.fetch(FetchDescriptor<TrackedShow>())) ?? []
        let due = shows.filter { show in
            guard show.list != .dropped, !show.isRetiredSource else { return false }
            guard !force, let refreshedAt = show.refreshedAt else { return true }

            return Date.now.timeIntervalSince(refreshedAt) > refreshInterval
        }

        for show in due {
            do {
                let latest = try await ShowCatalog.show(show.externalID)
                show.apply(latest)
            } catch {
                logger.warning("Could not refresh \(show.title): \(error.localizedDescription)")
            }
        }

        if due.isNotEmpty {
            save()
        }

        rescheduleAllNotifications(shows)
    }

    private func mergeDuplicates() {
        let shows = (try? context.fetch(FetchDescriptor<TrackedShow>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
        var seen: Set<String> = []

        for show in shows {
            if seen.contains(show.key) {
                context.delete(show)
            } else {
                seen.insert(show.key)
            }
        }

        if context.hasChanges {
            save()
        }
    }

    // MARK: Notifications

    private func requestNotificationPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }

        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    private func notificationID(key: String) -> String {
        "tracking-\(key)"
    }

    func scheduleNotification(for show: TrackedShow) {
        cancelNotification(key: show.key)

        guard show.notifiesOnRelease,
              !show.isRetiredSource,
              show.list == .watching || show.list == .wantToWatch,
              let airDate = show.upcomingAirDate
        else { return }

        let content = UNMutableNotificationContent()
        content.title = show.title
        content.body = L10n.trackingEpisodeOutBody(episodeLabel(for: show) ?? L10n.trackingNextEpisode)
        content.sound = .default
        content.threadIdentifier = "tracking"

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: airDate)
        let request = UNNotificationRequest(
            identifier: notificationID(key: show.key),
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )

        UNUserNotificationCenter.current().add(request) { [logger] error in
            if let error {
                logger.warning("Could not schedule release notification: \(error.localizedDescription)")
            }
        }
    }

    private func cancelNotification(key: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID(key: key)])
    }

    private func rescheduleAllNotifications(_ shows: [TrackedShow]) {
        for show in shows {
            scheduleNotification(for: show)
        }
    }

    /// "S9 E10" for TV, "Episode 1181" for anime.
    func episodeLabel(for show: TrackedShow) -> String? {
        guard let number = show.nextEpisodeNumber else { return nil }

        if let season = show.nextEpisodeSeason {
            return L10n.trackingSeasonEpisode(season, number)
        }
        return L10n.episodeNumber(number)
    }
}
