//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import CouchfinKit
import FactoryKit
import Logging
import SwiftUI

/// Couchfin: whether the signed-in server can be reached, for offline mode (Phase 1).
///
/// Its own check, because the app's `ServerConnectionManager` only checks while the Experimental automatic
/// connection switching is on. Checks the active connection at launch, when the network changes, when the
/// app comes back to the foreground, and on Retry.
@MainActor
final class OfflineStatus: ObservableObject {

    static let shared = OfflineStatus()

    /// Nil until the first check of this launch finishes.
    @Published
    private(set) var isOffline: Bool?
    @Published
    private(set) var isChecking = false

    private let logger = Logger.couchfin()
    private var checkTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var isStarted = false

    private init() {}

    /// Starts watching, or checks again for a newly signed-in session.
    func start() {
        guard !isStarted else {
            check()
            return
        }

        isStarted = true

        Container.shared
            .downloadManager()
            .$conditions
            .map(\.isOnline)
            .removeDuplicates()
            .dropFirst()
            // `@Published` sends before the property changes, so pass the new value along.
            .sink { [weak self] isOnline in self?.check(hasNetwork: isOnline) }
            .store(in: &cancellables)

        Notifications[.applicationWillEnterForeground]
            .publisher
            .sink { [weak self] _ in self?.check() }
            .store(in: &cancellables)

        check()
    }

    func check(hasNetwork: Bool? = nil) {
        guard let session = Container.shared.currentUserSession() else { return }

        checkTask?.cancel()
        isChecking = true

        let server = session.server
        let previousConnectionID = server.activeServerConnection?.id
        let accessToken = session.user.accessToken
        let hasNetwork = hasNetwork ?? Container.shared.downloadManager().conditions.isOnline

        retryTask?.cancel()
        checkTask = Task { [weak self] in
            var reachable = false

            // Tries every address of the server, and moves to the first that answers.
            if hasNetwork {
                let context = await NetworkConnectionContext.current()
                let resolution = await ServerConnectionManager.evaluate(server: server, accessToken: accessToken, context: context)

                if case let .connected(connection) = resolution {
                    reachable = true

                    if connection.id != previousConnectionID {
                        self?.logger.info("Switched server address", metadata: ["url": .string(connection.url.absoluteString)])
                        Notifications[.didChangeServerConnection].post(connection)
                    }
                }
            }

            guard !Task.isCancelled, let self else { return }

            if hasNetwork, !reachable {
                logger.info("Server check failed with a network connection")
                scheduleRetry()
            }
            isChecking = false
            update(isOffline: !reachable)

            if reachable {
                AutoDownloadManager.shared.scheduleRun(reason: "server reachable", after: .seconds(2))
            }
        }
    }

    /// Keeps trying every 30 seconds while there is a network but no address answers.
    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }

            self?.check()
        }
    }

    private func update(isOffline: Bool) {
        let previous = self.isOffline
        guard previous != isOffline else { return }

        self.isOffline = isOffline
        logger.info("Server \(isOffline ? "unreachable: offline mode" : "reachable")")

        // Back online (or online at launch): send positions saved offline and refresh the downloads.
        if !isOffline {
            DownloadPlayback.syncProgress()
            Container.shared.downloadManager().refreshFromServer()
        }
    }
}

/// Starts the offline check with the signed-in session, and opens On This Device when the app starts offline.
struct OfflineModeObserver: View {

    @ObservedObject
    private var status = OfflineStatus.shared
    @Binding
    var selectedTabID: String!
    /// The tab the app opens on.
    let firstTabID: String?

    @State
    private var didHandleLaunch = false

    @ContentBuilder
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onAppear {
                status.start()
            }
            .onChange(of: status.isOffline) { _, isOffline in
                guard let isOffline, !didHandleLaunch else { return }

                didHandleLaunch = true
                // Only from the first tab, so a tab the person already chose is kept.
                if isOffline,
                   Container.shared.downloadManager().currentRecords.contains(where: \.isPlayable),
                   selectedTabID == nil || selectedTabID == firstTabID {
                    selectedTabID = TabItem.onThisDeviceID
                }
            }
    }
}

/// Shown at the top of On This Device while the server can't be reached.
struct OfflineBanner: View {

    @ObservedObject
    private var status = OfflineStatus.shared
    let serverName: String

    @ContentBuilder
    var body: some View {
        if status.isOffline == true {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label(L10n.offline, systemImage: "wifi.slash")
                        .font(.headline)
                    Text(L10n.offlineDescription(serverName))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)

                Button {
                    status.check()
                } label: {
                    if status.isChecking {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(L10n.retry)
                        }
                    } else {
                        Label(L10n.retry, systemImage: "arrow.clockwise")
                    }
                }
                .disabled(status.isChecking)
            }
            .listRowBackground(AppTheme.cinemaBackground)
        }
    }
}

extension DownloadRecord {

    /// Has a finished file to play (also after the item was removed from the server).
    var isPlayable: Bool {
        mediaRelativePath != nil && (state == .completed || state == .removedFromServer)
    }
}
