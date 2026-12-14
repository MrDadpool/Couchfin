//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import KeychainSwift
import Logging

extension Container {

    var userSessionManager: Factory<UserSessionManager> {
        self { UserSessionManager() }
            .singleton
    }

    var currentUserSession: Factory<UserSession?> {
        self { self.userSessionManager().currentSession }
            .cached
    }
}

final class UserSessionManager: ObservableObject {

    enum State: Equatable {

        case initial
        case signedOut
        case signedIn
    }

    enum SignOutReason {

        case backgroundTimeout
        case explicit
        case authenticationExpired
        case accountUnavailable
    }

    @Injected(\.keychainService)
    private var keychain: KeychainSwift

    @Published
    private(set) var state: State = .initial

    @Published
    private(set) var currentSession: UserSession?

    struct ReauthenticationRequest {

        let server: ServerState
        let user: UserState
    }

    @Published
    private(set) var reauthenticationRequest: ReauthenticationRequest?

    @Published
    private(set) var pendingDeepLink: DeepLink?

    let routePublisher = PassthroughSubject<NavigationRoute, Never>()

    var cancellables = Set<AnyCancellable>()

    let logger = Logger.couchfin()

    @Injected(\.mediaPlayerManager)
    private(set) var mediaPlayerManager

    @MainActor
    private var sessionTransition: (id: UUID, task: Task<Void, Never>)?

    @MainActor
    private var currentUserChanges: AnyCancellable?

    @MainActor
    var hasActivePlayback: Bool {
        mediaPlayerManager.hasActivePlayback
    }

    init() {
        setupObservations()
    }

    @MainActor
    func start() async {
        // Couchfin: a background launch may already be restoring (`startForBackgroundLaunch()`).
        guard state == .initial, sessionTransition == nil else { return }

        do {
            if Defaults[.signOutOnClose] {
                Defaults[.lastSignedInUserID] = .signedOut
            }

            try await updateCurrentSession(with: resolveStoredSession())
        } catch {
            logger.error(
                "Unable to restore launch session",
                metadata: ["error": .string(error.localizedDescription)]
            )

            await updateCurrentSession(with: nil)
        }
    }

    /// Couchfin: restores the signed-in session for a background launch, which has no UI to call `start()`.
    /// Returns whether a session is running.
    ///
    /// The database is opened first: a background launch reaches here before the UI sets it up, the user
    /// lookup then failed, and `start()` treated the saved user as gone and signed out. The next open showed
    /// the user list instead of the last server. A failed restore here changes nothing, and the UI's
    /// `start()` restores normally when the app is opened.
    @MainActor
    func startForBackgroundLaunch() async -> Bool {
        guard state == .initial, sessionTransition == nil else { return currentSession != nil }
        guard !Defaults[.signOutOnClose] else { return false }

        do {
            try await CouchfinStore.setupDataStack()
            guard let session = try resolveStoredSession(isBackgroundLaunch: true) else { return false }

            // The UI may have restored or signed in while the database opened.
            guard state == .initial, sessionTransition == nil else { return currentSession != nil }

            await updateCurrentSession(with: session)
            return true
        } catch {
            logger.info(
                "Background launch did not restore the session",
                metadata: ["error": .string(error.localizedDescription)]
            )
            return false
        }
    }

    @MainActor
    func signIn(userID: String) async throws {
        reauthenticationRequest = nil
        Defaults[.lastSignedInUserID] = .signedIn(userID: userID)
        try await updateCurrentSession(with: resolveStoredSession())

        Task {
            await refreshServerInformationIfNeeded(reason: .explicitSignIn)
        }
    }

    /// Couchfin: a real sign out. `signOut(reason:)` only switches users: the saved login stays and tapping
    /// the user signs straight back in. This ends the session on the server, forgets the login on this
    /// device and returns to user selection, so signing back in asks for the password.
    @MainActor
    func signOutAndForgetLogin() async {
        guard let session = currentSession else { return }

        let userID = session.user.id
        let client = session.client

        // Best effort and off the critical path: an unreachable server must not hold up signing out.
        Task {
            try? await client.send(Paths.reportSessionEnded)
        }

        keychain.delete("\(userID)-accessToken")
        await signOut(reason: .explicit)
    }

    @MainActor
    func signOut(reason: SignOutReason) async {
        guard currentSession != nil || sessionTransition != nil else { return }

        let expiredSession = reason == .authenticationExpired ? currentSession : nil
        Defaults[.lastSignedInUserID] = .signedOut
        await updateCurrentSession(with: nil)
        if let expiredSession, currentSession == nil, Defaults[.lastSignedInUserID] == .signedOut {
            reauthenticationRequest = .init(server: expiredSession.server, user: expiredSession.user)
        }

        logger.info(
            "Signed out current user",
            metadata: ["reason": .string(String(describing: reason))]
        )
    }

    @MainActor
    func consumeReauthenticationRequest() -> ReauthenticationRequest? {
        defer { reauthenticationRequest = nil }
        return reauthenticationRequest
    }

    @MainActor
    private func stopActivePlayback() async {
        mediaPlayerManager.stop()
    }

    @MainActor
    func scheduleServerConnectionResolution() {
        currentSession?.serverConnectionManager.scheduleConnectionResolution()
    }

    @MainActor
    func handleOpenURL(
        _ url: URL,
        authenticationAction: LocalUserAuthenticationAction
    ) async {
        guard let deepLink = DeepLink(url) else { return }

        do {
            let deepLinkSession = try session(for: deepLink)
            let currentSession = currentSession
            let isSameUserSession = currentSession?.server.id == deepLinkSession.server.id && currentSession?.user.id == deepLinkSession
                .user.id

            if !isSameUserSession {
                try await authenticate(
                    user: deepLinkSession.user,
                    authenticationAction: authenticationAction
                )

                try await signIn(userID: deepLinkSession.user.id)
            }

            pendingDeepLink = deepLink
        } catch {
            logger.error(
                "Failed to process deep link",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    @MainActor
    func consumePendingDeepLink() -> DeepLink? {
        defer {
            pendingDeepLink = nil
        }

        return pendingDeepLink
    }

    @MainActor
    func appDidEnterBackground() {
        Defaults[.backgroundTimeStamp] = Date.now
    }

    @MainActor
    func appWillEnterForeground() async {
        scheduleServerConnectionResolution()

        Task {
            await refreshServerInformationIfNeeded(reason: .stale)
        }

        guard currentSession != nil, Defaults[.signOutOnBackground], !hasActivePlayback else { return }

        let backgroundedInterval = Date.now.timeIntervalSince(Defaults[.backgroundTimeStamp])

        if backgroundedInterval > Defaults[.backgroundSignOutInterval] {
            await signOut(reason: .backgroundTimeout)
        }
    }

    private enum ServerInformationRefreshReason {

        case explicitSignIn
        case stale
    }

    private func session(for deepLink: DeepLink) throws -> (server: ServerState, user: UserState) {
        guard let server = StoredValues[.Server.servers].first(where: { $0.id == deepLink.serverID }) else {
            throw DeepLinkError.missingServer(deepLink.serverID)
        }
        guard let user = StoredValues[.User.users].first(where: { $0.id == deepLink.userID && $0.serverID == server.id }) else {
            throw DeepLinkError.missingUser(deepLink.userID)
        }

        return (server, user)
    }

    private func authenticate(
        user: UserState,
        authenticationAction: LocalUserAuthenticationAction
    ) async throws {
        guard user.accessPolicy != .none else { return }

        let evaluatedPolicy = try await authenticationAction(
            policy: user.accessPolicy,
            reason: user.accessPolicy.authenticateReason(user: user)
        )

        guard let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy else { return }

        if let storedPin = keychain.get("\(user.id)-pin") {
            guard pinPolicy.pin == storedPin else {
                throw ErrorMessage(L10n.incorrectPinForUser(user.username))
            }
        }
    }

    @MainActor
    private func refreshServerInformationIfNeeded(reason: ServerInformationRefreshReason) async {
        guard let currentSession else { return }

        switch reason {
        case .explicitSignIn:
            break
        case .stale:
            guard Defaults[.lastServerInformationRefreshDate].isStale(with: .hours(24)) else { return }
        }

        do {
            try await currentSession.server.updateServerInfo()
            _ = try await currentSession.getUser(id: currentSession.user.id)

            Defaults[.lastServerInformationRefreshDate] = Date.now
        } catch {
            logger.error(
                "Unable to refresh server and user information",
                metadata: ["error": .string(error.localizedDescription)]
            )
        }
    }

    private func setupObservations() {
        Notifications[.applicationDidEnterBackground]
            .publisher
            .sink { [weak self] in
                Task { @MainActor in
                    self?.appDidEnterBackground()
                }
            }
            .store(in: &cancellables)

        Notifications[.applicationWillEnterForeground]
            .publisher
            .sink { [weak self] in
                Task { @MainActor in
                    await self?.appWillEnterForeground()
                }
            }
            .store(in: &cancellables)

        observeSocketCommands()
    }

    @MainActor
    private func updateCurrentSession(with newSession: UserSession?) async {
        let previous = sessionTransition?.task
        let id = UUID()

        let task = Task {
            await previous?.value
            await applyCurrentSession(newSession)
        }

        sessionTransition = (id, task)
        await task.value

        if sessionTransition?.id == id {
            sessionTransition = nil
        }
    }

    /// Serialize transitions because starting and stopping session services can suspend
    @MainActor
    private func applyCurrentSession(_ newSession: UserSession?) async {
        let previousSession = currentSession

        currentUserChanges = nil
        await stopActivePlayback()
        previousSession?.willStop()
        await newSession?.willStart()

        currentSession = newSession
        Container.shared.currentUserSession.reset()

        if newSession == nil {
            state = .signedOut
        } else {
            state = .signedIn
        }

        currentUserChanges = newSession?.users
            .changes
            .sink { [weak self, weak newSession] change in
                guard let session = newSession else { return }

                switch change {
                case let .updated(user):
                    guard user.id == session.user.id, user.policy?.isDisabled == true else { return }

                case let .deleted(id):
                    guard id == session.user.id else { return }
                }

                Task { @MainActor [weak self, weak session] in
                    guard let self, let session, self.currentSession === session else { return }

                    await self.signOut(reason: .accountUnavailable)
                }
            }

        newSession?.didStart()
    }

    /// - Parameter isBackgroundLaunch: never forget the saved user. A locked phone hides the keychain token
    ///   from a background launch, so a missing user or token there does not mean the login is gone.
    private func resolveStoredSession(isBackgroundLaunch: Bool = false) throws -> UserSession? {
        guard case let .signedIn(userId) = Defaults[.lastSignedInUserID] else { return nil }
        guard let user = StoredValues[.User.users].first(property: \.id, equalTo: userId),
              let server = StoredValues[.Server.servers].first(property: \.id, equalTo: user.serverID)
        else {
            if !isBackgroundLaunch {
                Defaults[.lastSignedInUserID] = .signedOut
            }
            throw UserSessionError.invalidStoredSession(userID: userId)
        }

        // Couchfin: without a token the session can't talk to the server. Send the user back to sign in
        // rather than restoring a session that fails (this used to crash every launch).
        guard user.hasAccessToken else {
            if isBackgroundLaunch {
                throw UserSessionError.missingAccessToken(userID: userId)
            }
            Defaults[.lastSignedInUserID] = .signedOut
            reauthenticationRequest = .init(server: server, user: user)
            throw UserSessionError.missingAccessToken(userID: userId)
        }

        return .init(
            server: server,
            user: user
        )
    }
}
