//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import SwiftUI

struct ConnectToServerView: View {

    @AppTheme
    private var theme

    @FocusState
    private var isURLFocused: Bool

    @Router
    private var router

    @State
    private var duplicateServer: ServerState? = nil
    @State
    private var url: String = ""
    @State
    private var viewModel = ConnectToServerViewModel()

    private let timer = Timer.publish(every: 12, on: .main, in: .common).autoconnect()

    /// Couchfin: opened from Settings, so there is no user list to return to: sign in next.
    var signsInAfterConnecting = false

    private func onEvent(_ event: ConnectToServerViewModel._Event) {
        switch event {
        case let .connected(server):
            UIDevice.feedback(.success)
            Notifications[.didConnectToServer].post(server)

            if signsInAfterConnecting {
                router.route(to: .userSignIn(server: server))
            } else {
                router.dismiss()
            }

        case let .duplicateServer(server):
            UIDevice.feedback(.warning)
            duplicateServer = server

        case .error:
            isURLFocused = true
        }
    }

    @ContentBuilder
    private var connectSection: some View {
        Section {
            TextField(L10n.url, text: $url)
                .disableAutocorrection(true)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .focused($isURLFocused)
                .submitLabel(.go)
                .onSubmit(connect)
        } header: {
            Text(L10n.connectToServer)
        } footer: {
            Text(L10n.serverAddressHelp)
        }

        if viewModel.state == .connecting {
            Button(role: .cancel) {
                viewModel.cancel()
            } label: {
                Text(L10n.cancel)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            #if os(iOS)
            .controlSize(.large)
            #endif
            .frame(minHeight: 50)
        } else {
            Button {
                connect()
            } label: {
                Text(L10n.connect)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(theme.accentColor)
            #if os(iOS)
            .controlSize(.large)
            #endif
            .frame(minHeight: 50)
            .disabled(url.nilIfBlank == nil)
        }
    }

    private func connect() {
        guard viewModel.state != .connecting, let address = url.nilIfBlank else { return }

        isURLFocused = false
        viewModel.connect(url: address.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Local Servers Section

    @ContentBuilder
    private var localServersSection: some View {
        Section {
            if viewModel.localServers.isEmpty {
                Text(L10n.noLocalServersFound)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(viewModel.localServers) { server in
                    LocalServerButton(server: server) {
                        url = server.currentURL.absoluteString
                        viewModel.connect(url: server.currentURL.absoluteString)
                    }
                }
            }
        } header: {
            Text(L10n.localServers)
        } footer: {
            Text(L10n.localServerDiscoveryHelp)
        }
    }

    @ContentBuilder
    private var contentView: some View {
        #if os(iOS)
        List {
            connectSection

            localServersSection
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: viewModel.state == .connecting) {
            router.dismiss()
        }
        #else
        SplitLoginWindowView(
            isLoading: viewModel.state == .connecting
        ) {
            connectSection
        } trailingContentView: {
            localServersSection
        }
        #endif
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        contentView
            .navigationTitle(L10n.connect)
            .interactiveDismissDisabled(viewModel.state == .connecting)
            .onFirstAppear {
                isURLFocused = true
                viewModel.searchForServers()
            }
            .onReceive(timer) { _ in
                guard viewModel.state != .connecting else { return }

                viewModel.searchForServers()
            }
            .onDisappear {
                viewModel.cancel()
            }
            .onReceive(viewModel.events, perform: onEvent)
            .topBarTrailing {
                if viewModel.state == .connecting {
                    ProgressView()
                }
            }
            .sheet(item: $duplicateServer) { server in
                DuplicateServerConnectionView(server: server) {
                    viewModel.addConnection(serverState: server)
                    duplicateServer = nil
                    router.dismiss()
                }
            }
            .errorAlert(viewModel.events)
    }
}
