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

    /// Couchfin: the saved server waiting on the delete confirmation.
    @State
    private var serverPendingDeletion: ServerState?
    /// Couchfin: StoredValues is not observed, so bump this to redraw the server list after a delete.
    @State
    private var storeRevision = 0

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
            #if !os(tvOS)
            AppearanceThemeSettings(appearance: $appearance, accentColor: $accentColor)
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

                // Couchfin: add another server (or an Emby server) without switching user first.
                ChevronButton(L10n.addServer) {
                    router.route(to: .addServer)
                }

                #if os(iOS)
                if userSession.userData.policy?.isAdministrator == true {
                    ChevronButton(L10n.dashboard) {
                        router.route(to: .adminDashboard)
                    }
                }
                #endif
            }

            otherServersSection(current: userSession)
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

    // MARK: - Other servers (Couchfin)

    /// Every other saved sign-in, one tap away. Before, reaching another server meant Switch User first.
    @ContentBuilder
    private func otherServersSection(current: UserSession) -> some View {
        let _ = storeRevision
        let servers = StoredValues[.Server.servers]
        let others = StoredValues[.User.users]
            .filter { $0.id != current.user.id }
            .compactMap { user in servers.first { $0.id == user.serverID }.map { (user: user, server: $0) } }

        if others.isNotEmpty {
            Section(L10n.servers) {
                ForEach(others, id: \.user.id) { entry in
                    Button {
                        Task { @MainActor in
                            do {
                                try await userSessionManager.signIn(userID: entry.user.id)
                                UIDevice.feedback(.success)
                                #if !os(macOS)
                                router.dismiss()
                                #endif
                            } catch {
                                UIDevice.feedback(.error)
                            }
                        }
                    } label: {
                        LabeledContent {
                            Text(entry.server.isEmby ? L10n.emby : L10n.jellyfin)
                        } label: {
                            Text(entry.server.name)
                            Text(verbatim: [entry.user.username, Self.address(of: entry.server)].joined(separator: " · "))
                        }
                    }
                    .foregroundStyle(.primary)
                    // Couchfin: remove a saved server (and its saved users) right here. The server you
                    // are signed in to is left out: delete that one after Switch User.
                    .if(entry.server.id != current.server.id) { row in
                        row
                            #if !os(tvOS)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(L10n.delete, systemImage: "trash", role: .destructive) {
                                        serverPendingDeletion = entry.server
                                    }
                                }
                            #endif
                                .contextMenu {
                                Button(L10n.deleteServer, systemImage: "trash", role: .destructive) {
                                    serverPendingDeletion = entry.server
                                }
                            }
                    }
                }
            }
            .alert(
                L10n.deleteServer,
                isPresented: Binding(
                    get: { serverPendingDeletion != nil },
                    set: {
                        if !$0 {
                            serverPendingDeletion = nil
                        }
                    }
                ),
                presenting: serverPendingDeletion
            ) { server in
                Button(L10n.delete, role: .destructive) {
                    delete(server: server)
                }
            } message: { server in
                Text(L10n.confirmDeleteServerAndUsers(server.name))
            }
        }
    }

    private func delete(server: ServerState) {
        do {
            try server.delete()
            Notifications[.didDeleteServer].post(server)
            UIDevice.feedback(.success)
        } catch {
            UIDevice.feedback(.error)
        }
        serverPendingDeletion = nil
        storeRevision += 1
    }

    /// host:port, enough to tell two servers with the same name apart.
    private static func address(of server: ServerState) -> String {
        let url = server.effectiveServerURL
        return [url.host(), url.port.map(String.init)].compactMap(\.self).joined(separator: ":")
    }

    // MARK: - Customization Section

    @ContentBuilder
    private var customizeSection: some View {
        Section {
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
