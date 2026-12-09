//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct SettingsView: View {

    #if !os(tvOS)
    @Default
    private var appearance: AppAppearance
    #endif

    @Default
    private var accentColor: Color

    @InjectedObject(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    #if os(iOS)
    /// Couchfin: Settings is also a tab; a tab has nothing to close.
    @ViewContextContains(.isTabRoot)
    private var isTabRoot
    #endif

    init() {
        let userID = Container.shared.userSessionManager().currentSession?.user.id ?? "default"
        #if !os(tvOS)
        _appearance = Default(.userAppearance(userID: userID))
        #endif
        _accentColor = Default(.userAccentColor(userID: userID))
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        Form(image: .couchfinLogo) {
            #if os(macOS)
            MacAppearanceSettings(appearance: $appearance, accentColor: $accentColor)
            #endif
            serverSection
            Section(L10n.playback) {
                ChevronButton(L10n.videoPlayer) {
                    router.route(to: .videoPlayerSettings)
                }
                ChevronButton(L10n.playbackQuality.localizedCapitalized) {
                    router.route(to: .playbackQualitySettings)
                }
            }
            customizeSection
            diagnosticsSection
        }
        #if !os(tvOS)
        .navigationTitle(L10n.settings)
        #endif
        #if os(iOS)
        .if(!isTabRoot) { view in
            view.navigationBarCloseButton {
                router.dismiss()
            }
        }
        #endif
    }

    // MARK: - Server Section

    @ContentBuilder
    private var serverSection: some View {
        if let userSession = userSessionManager.currentSession {
            Section {
                UserProfileRow(user: userSession.userData) {
                    router.route(to: .localUserSettings(user: userSession.userData))
                }

                ChevronButton(
                    L10n.server,
                    action: {
                        router.route(to: .editLocalServer(server: userSession.server))
                    }
                ) {
                    Label {
                        Text(userSession.server.name)
                    } icon: {
                        if !userSession.server.isVersionCompatible {
                            Image(systemName: "exclamationmark.circle.fill")
                        }
                    }
                    .labelStyle(.sectionFooterWithImage(imageStyle: .orange))
                }

                #if os(iOS)
                if userSession.userData.policy?.isAdministrator == true {
                    ChevronButton(L10n.dashboard) {
                        router.route(to: .adminDashboard)
                    }
                }
                #endif
            }
        }

        // Couchfin: both on every platform. Switch user keeps the saved login; Sign Out forgets it.
        Section {
            Button {
                Task { @MainActor in
                    UIDevice.impact(.medium)
                    await userSessionManager.signOut(reason: .explicit)
                    #if !os(macOS)
                    // Closes Settings when it is a sheet. On Mac, Settings is a sidebar item and
                    // dismissing there closes the whole window.
                    router.dismiss()
                    #endif
                }
            } label: {
                Text(L10n.switchUser)
            }

            Button(role: .destructive) {
                Task { @MainActor in
                    UIDevice.impact(.medium)
                    await userSessionManager.signOutAndForgetLogin()
                    #if !os(macOS)
                    // Closes Settings when it is a sheet. On Mac, Settings is a sidebar item and
                    // dismissing there closes the whole window.
                    router.dismiss()
                    #endif
                }
            } label: {
                Text(L10n.signOut)
            }
        } footer: {
            Text(L10n.signOutDescription)
        }
    }

    // MARK: - Customization Section

    @ContentBuilder
    private var customizeSection: some View {
        Section {
            #if os(iOS)
            Picker(L10n.appearance, selection: $appearance)
            #endif

            #if !os(macOS)
            ColorPicker(L10n.accentColor, selection: $accentColor, supportsOpacity: false)
            #endif

            ChevronButton(L10n.advanced) {
                router.route(to: .customizeSettingsView)
            }
        } header: {
            Text(L10n.customize)
        } footer: {
            Text(L10n.viewsMayRequireRestart)
        }
    }

    // MARK: - Diagnostics Section

    @ContentBuilder
    private var diagnosticsSection: some View {
        Section {
            if ExperimentalSettingsView.isEnabled {
                ChevronButton(L10n.experimental) {
                    router.route(to: .experimentalSettings)
                }
            }

            ChevronButton(L10n.logs) {
                router.route(to: .log)
            }

            #if DEBUG
            ChevronButton("Debug") {
                router.route(to: .debugSettings)
            }
            #endif
        }
    }
}
