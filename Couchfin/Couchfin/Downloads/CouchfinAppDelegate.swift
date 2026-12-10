//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import UIKit

/// Couchfin: background download events arrive only through the application delegate; there is no
/// scene-based equivalent for `handleEventsForBackgroundURLSession`.
final class CouchfinAppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Couchfin: auto-download's background refresh must be registered before launch finishes.
        AutoDownloadManager.registerBackgroundTask()

        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AutoDownloadManager.scheduleBackgroundRefresh()
            }
        }

        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == DownloadManager.sessionIdentifier else {
            completionHandler()
            return
        }

        MainActor.assumeIsolated {
            Container.shared.downloadManager().setBackgroundCompletionHandler(completionHandler)
        }
    }
}
