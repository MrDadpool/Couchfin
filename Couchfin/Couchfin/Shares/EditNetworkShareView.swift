//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Adds a WebDAV share, or edits a saved one. Saving first lists the share's root, so a wrong address or
/// password is caught here rather than on the browse screen.
struct EditNetworkShareView: View {

    /// The share being edited; nil when adding one.
    let share: NetworkShare?

    @AppTheme
    private var theme

    @Router
    private var router

    @State
    private var name = ""
    @State
    private var address = ""
    @State
    private var username = ""
    @State
    private var password = ""
    @State
    private var isChecking = false
    @State
    private var errorMessage: String?
    @State
    private var checkTask: Task<Void, Never>?

    private var canSave: Bool {
        address.nilIfBlank != nil && !isChecking
    }

    @ContentBuilder
    var body: some View {
        Form {
            Section {
                TextField(L10n.name, text: $name)
                TextField(L10n.url, text: $address)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
            } footer: {
                Text(L10n.shareAddressHelp)
            }

            Section {
                TextField(L10n.username, text: $username)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                SecureField(L10n.password, text: $password)
                    .textContentType(.password)
            } footer: {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                } else {
                    Text(L10n.shareCredentialsHelp)
                }
            }

            Section {
                Button {
                    save()
                } label: {
                    Text(L10n.save)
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
                .disabled(!canSave)
            }
        }
        .navigationTitle(share == nil ? L10n.addShare : L10n.editShare)
        .interactiveDismissDisabled(isChecking)
        .topBarTrailing {
            if isChecking {
                ProgressView()
            }
        }
        .onFirstAppear {
            guard let share else { return }

            name = share.name
            address = share.url.absoluteString
            username = share.username ?? ""
            password = NetworkShareStore.shared.password(for: share.id) ?? ""
        }
        .onDisappear {
            checkTask?.cancel()
        }
    }

    private func save() {
        guard canSave, let typed = address.nilIfBlank?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }

        let user = username.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        let credentials = user.map { WebDAVCredentials(username: $0, password: password) }

        isChecking = true
        errorMessage = nil

        checkTask = Task {
            defer { isChecking = false }

            do {
                let url = try await reachableURL(for: typed, credentials: credentials)
                guard !Task.isCancelled else { return }

                let saved = NetworkShare(
                    id: share?.id ?? UUID().uuidString,
                    name: name.nilIfBlank ?? url.host(percentEncoded: false) ?? typed,
                    url: url,
                    username: user
                )
                NetworkShareStore.shared.save(saved, password: password)
                router.dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Without a scheme, tries HTTPS, then HTTP (many home NAS boxes serve WebDAV on plain HTTP).
    private func reachableURL(for typed: String, credentials: WebDAVCredentials?) async throws -> URL {
        let candidates = typed.contains("://") ? [typed] : ["https://" + typed, "http://" + typed]
        let client = WebDAVClient(credentials: credentials)
        var lastError: Error = WebDAVError.notWebDAV

        for candidate in candidates {
            guard let url = URL(string: candidate)?.withTrailingSlash, url.host() != nil else { continue }

            do {
                _ = try await client.list(url)
                return url
            } catch let WebDAVError.unreachable(underlying) {
                lastError = WebDAVError.unreachable(underlying)
            }
        }

        throw lastError
    }
}
