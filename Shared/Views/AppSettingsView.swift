//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

// TODO: move sign out-stuff into super user when implemented

struct AppSettingsView: View {

    @Default(.selectUserUseSplashscreen)
    private var selectUserUseSplashscreen
    @Default(.selectUserAllServersSplashscreen)
    private var selectUserAllServersSplashscreen

    @Default(.backgroundSignOutInterval)
    private var backgroundSignOutInterval
    @Default(.signOutOnBackground)
    private var signOutOnBackground
    @Default(.signOutOnClose)
    private var signOutOnClose

    #if !os(tvOS)
    @Default(.appAppearance)
    private var appearance
    #endif
    #if !os(tvOS)
    @Default(.userAccentColor(userID: "default"))
    private var accentColor
    #endif
    #if os(iOS)
    @Default(.VideoPlayer.tabletopReflection)
    private var tabletopReflection
    @Default(.VideoPlayer.localAutoPlay)
    private var localAutoPlay
    @Default(.Downloads.allowCellular)
    private var downloadsAllowCellular
    @Default(.Downloads.autoDownloadChargingOnly)
    private var autoDownloadChargingOnly
    @Default(.Downloads.autoDownloadStorageCapGB)
    private var autoDownloadStorageCapGB
    #endif

    @Router
    private var router

    @StoredValue(.Server.servers)
    private var servers

    #if os(tvOS)
    private var selectedServer: ServerState? {
        servers.first { server in
            selectUserAllServersSplashscreen == .server(id: server.id)
        }
    }
    #endif

    @ContentBuilder
    private var serverPicker: some View {
        Picker(L10n.servers, selection: $selectUserAllServersSplashscreen) {
            Label(L10n.random, systemImage: "dice.fill")
                .tag(SelectUserServerSelection.all)

            ForEach(servers.sorted(using: \.name)) { server in
                Text(server.name)
                    .tag(SelectUserServerSelection.server(id: server.id))
            }
        }
    }

    @ContentBuilder
    var body: some View {
        Form(image: .couchfinLogo) {
            Section(L10n.couchfin) {
                ChevronButton(L10n.aboutApp) {
                    router.route(to: .aboutApp)
                }
            }

            #if !os(tvOS)
            AppearanceThemeSettings(appearance: $appearance, accentColor: $accentColor)
            #endif

            #if os(iOS)
            // Couchfin ships a single app icon, so the upstream App Icon picker is hidden.
            if !selectUserUseSplashscreen {
                Section(L10n.customize) {
                    Picker(
                        L10n.appearance,
                        selection: $appearance
                    )
                }
            }
            #else
            // Section(L10n.customize) {
            //     ChevronButton(L10n.appIcon) {
            //         router.route(to: .appIconSelector)
            //     }
            // }
            #endif

            #if os(iOS)
            // Couchfin: also here, because device files play signed out.
            Section {
                Toggle(L10n.tabletopReflection, isOn: $tabletopReflection)
            } footer: {
                Text(L10n.tabletopReflectionDescription)
            }

            Section {
                Toggle(L10n.localAutoPlay, isOn: $localAutoPlay)
            } footer: {
                Text(L10n.localAutoPlayDescription)
            }

            Section {
                Toggle(L10n.downloadOverCellular, isOn: $downloadsAllowCellular)
            } header: {
                Text(L10n.downloads)
            } footer: {
                Text(L10n.downloadOverCellularDescription)
            }

            // Couchfin: auto-download (Phase 2). Turned on per show in its Download sheet.
            Section {
                Toggle(L10n.autoDownloadChargingOnly, isOn: $autoDownloadChargingOnly)

                Picker(L10n.autoDownloadStorageLimit, selection: $autoDownloadStorageCapGB) {
                    ForEach(Defaults.Keys.Downloads.storageCapChoicesGB, id: \.self) { gigabytes in
                        Text(gigabytes == 0 ? L10n.autoDownloadNoLimit : L10n.storageGigabytes(gigabytes.formatted()))
                            .tag(gigabytes)
                    }
                }
            } header: {
                Text(L10n.autoDownload)
            } footer: {
                Text(L10n.autoDownloadSettingsDescription)
            }
            #endif

            Section {
                Toggle(L10n.useSplashscreen, isOn: $selectUserUseSplashscreen)

                if selectUserUseSplashscreen {
                    #if os(tvOS)
                    ListRowMenu(L10n.servers) {
                        if selectUserAllServersSplashscreen == .all {
                            Label(L10n.random, systemImage: "dice.fill")
                        } else if let selectedServer {
                            Text(selectedServer.name)
                        } else {
                            Text(L10n.none)
                        }
                    } content: {
                        serverPicker
                    }
                    #else
                    serverPicker
                    #endif
                }
            } header: {
                Text(L10n.splashscreen)
            } footer: {
                if selectUserUseSplashscreen {
                    Text(L10n.splashscreenFooter)
                }
            }

            Section {
                Toggle(L10n.signoutClose, isOn: $signOutOnClose)
            } footer: {
                Text(L10n.signoutCloseFooter)
            }

            Section {
                Toggle(L10n.signoutBackground, isOn: $signOutOnBackground)

                if signOutOnBackground {
                    HourMinutePicker(title: L10n.duration, interval: $backgroundSignOutInterval)
                }
            } footer: {
                Text(L10n.signoutBackgroundFooter)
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
        .animation(.linear, value: selectUserUseSplashscreen)
        .animation(.linear, value: signOutOnBackground)
        .navigationTitle(L10n.advanced)
        .navigationBarCloseButton {
            router.dismiss()
        }
    }
}
