//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

/// App menu: Switch User and Sign Out, under where Settings would be, while someone is signed in.
struct AccountCommands: Commands {

    @ObservedObject
    private var userSessionManager = Container.shared.userSessionManager()

    @ContentBuilder
    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button(L10n.switchUser) {
                Task { @MainActor in
                    await userSessionManager.signOut(reason: .explicit)
                }
            }
            .disabled(userSessionManager.currentSession == nil)

            Button(L10n.signOut) {
                Task { @MainActor in
                    await userSessionManager.signOutAndForgetLogin()
                }
            }
            .disabled(userSessionManager.currentSession == nil)
        }
    }
}

/// Couchfin for Mac. M0: launches to server connect and sign in (PLAN.md §3b).
@main
struct CouchfinApp: App {

    init() {
        Self.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 720, minHeight: 480)
                // Videos opened from Finder go to this window instead of opening another one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            AccountCommands()
        }

        Settings {
            MacSettingsWindow()
        }

        Window(Text(verbatim: "Couchfin"), id: MacPlayerWindow.windowID) {
            MacPlayerWindow()
        }
        .defaultSize(width: 1280, height: 720)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
    }
}
