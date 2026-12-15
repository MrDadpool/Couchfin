//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

// Sign-in. Jellyfin's Quick Connect screen already shows a code and waits, which is exactly Plex's
// plex.tv/link flow: the code is a Plex PIN, the "secret" is the PIN's ID.

extension PlexBridge {

    static let pinSecretPrefix = "plexpin-"

    /// `/identity` needs no token; with a token, `/` also gives the server's name.
    func publicInfo(context: Context) async throws -> PublicSystemInfo {
        let identity: PlexResponse<PlexMediaContainer> = try await pms("/identity", context: context, authenticated: false)

        guard let machineIdentifier = identity.mediaContainer.machineIdentifier else { throw PlexError.badResponse }

        var name: String?
        if context.token != nil {
            let root: PlexResponse<PlexMediaContainer>? = try? await pms("/", context: context)
            name = root?.mediaContainer.friendlyName
        }

        return PublicSystemInfo(
            id: machineIdentifier,
            isStartupWizardCompleted: true,
            productName: Self.productName,
            serverName: name ?? "Plex",
            version: identity.mediaContainer.version
        )
    }

    func initiatePin(context: Context) async throws -> QuickConnectResult {
        // A short (non-strong) PIN is the 4-character code people type at plex.tv/link.
        let pin: PlexPin = try await account(
            accountURL,
            path: "/api/v2/pins",
            method: "POST",
            form: [URLQueryItem(name: "strong", value: "false")],
            token: nil,
            context: context
        )

        return QuickConnectResult(
            appName: "Couchfin",
            appVersion: context.version,
            code: pin.code,
            deviceID: context.clientIdentifier,
            deviceName: context.deviceName,
            isAuthenticated: false,
            secret: Self.pinSecretPrefix + String(pin.id)
        )
    }

    func checkPin(secret: String?, context: Context) async throws -> QuickConnectResult {
        guard let id = Self.pinID(secret) else { throw PlexError.status(400) }

        let pin: PlexPin = try await account(accountURL, path: "/api/v2/pins/\(id)", token: nil, context: context)

        if let token = pin.authToken, token.isNotEmpty {
            await state.setPinToken(token, for: id)
            return QuickConnectResult(isAuthenticated: true, secret: secret)
        }

        return QuickConnectResult(code: pin.code, isAuthenticated: false, secret: secret)
    }

    func authenticate(pinSecret: String, context: Context) async throws -> AuthenticationResult {
        guard let id = Self.pinID(pinSecret) else { throw PlexError.status(400) }

        var token = await state.takePinToken(id)
        if token == nil {
            let pin: PlexPin = try await account(accountURL, path: "/api/v2/pins/\(id)", token: nil, context: context)
            token = pin.authToken
        }

        guard let token, token.isNotEmpty else { throw PlexError.notSignedIn }

        return try await finishSignIn(accountToken: token, context: context)
    }

    func authenticate(username: String, password: String, context: Context) async throws -> AuthenticationResult {
        let account: PlexAccount = try await account(
            accountURL,
            path: "/api/v2/users/signin",
            method: "POST",
            form: [
                URLQueryItem(name: "login", value: username),
                URLQueryItem(name: "password", value: password),
                URLQueryItem(name: "rememberMe", value: "true"),
            ],
            token: nil,
            context: context
        )

        guard let token = account.authToken, token.isNotEmpty else { throw PlexError.notSignedIn }

        await state.setAccount(account, for: token)
        return try await finishSignIn(accountToken: token, context: context)
    }

    /// The account token signs in to plex.tv; the server may want its own token (always for a shared server).
    /// Finds this server among the account's servers and signs in with that server's token.
    private func finishSignIn(accountToken: String, context: Context) async throws -> AuthenticationResult {
        let identity: PlexResponse<PlexMediaContainer> = try await pms("/identity", context: context, authenticated: false)
        guard let machineIdentifier = identity.mediaContainer.machineIdentifier else { throw PlexError.badResponse }

        let account: PlexAccount = try await accountInfo(token: accountToken, context: context)

        let resources: [PlexResource] = try await self.account(
            clientsURL,
            path: "/api/v2/resources",
            form: [
                URLQueryItem(name: "includeHttps", value: "1"),
                URLQueryItem(name: "includeRelay", value: "1"),
            ],
            token: accountToken,
            context: context
        )

        guard let server = resources.first(where: { $0.isServer && $0.clientIdentifier == machineIdentifier }) else {
            throw PlexError.serverNotOnAccount
        }

        // `/identity` is unauthenticated, so anything at the typed address can claim to be this server.
        // Only hand a token to an address plex.tv lists for it, and never the account token: that one
        // unlocks the whole plex.tv account. A Tailscale or other address needs adding in Plex under
        // Settings > Network > Custom server access URLs.
        guard server.lists(context.server) else {
            throw PlexError.addressNotListed
        }
        guard let serverToken = server.accessToken else {
            throw PlexError.serverNotOnAccount
        }

        let serverContext = context.with(token: serverToken)

        // Fails early (401) when the token cannot read this server.
        let _: PlexResponse<PlexMediaContainer> = try await pms("/library/sections", context: serverContext)

        await state.setAccount(account, for: serverToken)

        return AuthenticationResult(
            accessToken: serverToken,
            serverID: machineIdentifier,
            user: userDto(account: account, id: nil, serverID: machineIdentifier, serverName: server.name)
        )
    }

    func accountInfo(token: String, context: Context) async throws -> PlexAccount {
        if let cached = await state.account(for: token) {
            return cached
        }

        let account: PlexAccount = try await self.account(accountURL, path: "/api/v2/user", token: token, context: context)
        await state.setAccount(account, for: token)
        return account
    }

    /// The signed-in Plex user as a Jellyfin user. A shared server's token cannot read the plex.tv account;
    /// then the user keeps the ID the app asked for and a plain name.
    func user(id: String?, context: Context) async throws -> UserDto {
        guard let token = context.token else { throw PlexError.notSignedIn }

        let account = try? await accountInfo(token: token, context: context)
        return userDto(account: account, id: id, serverID: nil, serverName: nil)
    }

    func userDto(account: PlexAccount?, id: String?, serverID: String?, serverName: String?) -> UserDto {
        var policy = UserPolicy(authenticationProviderID: "", passwordResetProviderID: "")
        policy.isAdministrator = false
        policy.isHidden = false
        policy.isDisabled = false
        policy.enableAllFolders = true
        policy.enableMediaPlayback = true
        policy.enableContentDownloading = true
        policy.enableContentDeletion = false
        policy.enableLiveTvAccess = false
        policy.enableRemoteAccess = true
        policy.enableVideoPlaybackTranscoding = true
        policy.enableAudioPlaybackTranscoding = true
        policy.enablePlaybackRemuxing = true

        var configuration = UserConfiguration()
        configuration.enableNextEpisodeAutoPlay = true
        configuration.isPlayDefaultAudioTrack = false
        configuration.isRememberAudioSelections = true
        configuration.isRememberSubtitleSelections = true
        configuration.isHidePlayedInLatest = false
        configuration.subtitleMode = .default

        var user = UserDto()
        user.id = id ?? account?.uuid ?? account?.id.map { "plex-user-\($0)" } ?? "plex-user"
        user.name = account?.title ?? account?.username ?? "Plex"
        user.serverID = serverID
        user.serverName = serverName
        user.hasPassword = true
        user.hasConfiguredPassword = true
        user.policy = policy
        user.configuration = configuration
        return user
    }

    static func pinID(_ secret: String?) -> Int? {
        guard let secret, secret.hasPrefix(pinSecretPrefix) else { return nil }

        return Int(secret.dropFirst(pinSecretPrefix.count))
    }
}

extension Context {

    func with(token: String) -> Context {
        Context(server: server, token: token, clientIdentifier: clientIdentifier, deviceName: deviceName, version: version)
    }

    init(server: URL, token: String?, clientIdentifier: String, deviceName: String, version: String) {
        self.server = server
        self.token = token
        self.clientIdentifier = clientIdentifier
        self.deviceName = deviceName
        self.version = version
    }
}
