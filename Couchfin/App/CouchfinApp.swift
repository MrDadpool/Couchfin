//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI
import UIKit

@main
struct CouchfinApp: App {

    // Couchfin: background download events (`handleEventsForBackgroundURLSession`).
    @UIApplicationDelegateAdaptor(CouchfinAppDelegate.self)
    private var appDelegate

    init() {
        Self.configure()

        // Couchfin: reconnect background downloads that ran while the app was closed.
        _ = Container.shared.downloadManager()

        // Couchfin: Files only lists "On My iPhone › Couchfin" when the folder has something in it.
        LocalMediaLibrary.prepareDocumentsFolder()

        UIScrollView.appearance().keyboardDismissMode = .onDrag

        // Sometimes the tab bar won't appear properly on push, always have material background.
        UITabBar.appearance().scrollEdgeAppearance = UITabBarAppearance(idiom: .unspecified)

        Task {
            await CouchfinSpotlight.addCouchfinToSpotlight()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

extension UINavigationController {

    /// Remove back button text
    override open func viewWillLayoutSubviews() {
        navigationBar.topItem?.backButtonDisplayMode = .minimal
    }
}
