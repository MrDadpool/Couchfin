//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import Foundation
import JellyfinAPI
import Logging
import Network
import Pulse

@MainActor
@Stateful
final class ServerConnectionManager: ObservableObject {

    init() {
        // Build the @Stateful core now: built lazily, it publishes `state` during a view update.
        _ = core
    }

    @CasePathable
    enum Action {

        case resolveActiveConnection
        case scheduleConnectionResolution
        case start
        case stop

        case _resolutionDidUpdate(Resolution)

        var transition: Transition {
            switch self {
            case .scheduleConnectionResolution, .start:
                .none
            // Couchfin: no transition of its own. It ends by sending `_resolutionDidUpdate`, a transition,
            // which the state core refused while this one was still running ("A new transition action
            // started while another transition action is in progress!"), so the result never landed.
            // `isResolving` keeps one evaluation at a time, as the transition did.
            case .resolveActiveConnection:
                .none
            case let ._resolutionDidUpdate(.connected(connection)):
                .to(.connected(connection))
            case let ._resolutionDidUpdate(.unreachable(connections)):
                .to(.unreachable(connections))
            case .stop:
                .to(.initial)
            }
        }
    }

    enum State: Equatable {

        case initial
        case evaluating
        case connected(ServerConnection)
        case unreachable([ServerConnection])
    }

    enum Resolution: Equatable {

        case connected(ServerConnection)
        case unreachable([ServerConnection])
    }

    private static let logger = Logger.couchfin()

    private let queue = DispatchQueue(label: "Couchfin.ServerConnectionMonitor")

    private weak var userSession: UserSession?
    private var monitor: NWPathMonitor?
    private var isStarted = false
    private var context: NetworkConnectionContext = .unavailable
    private var evaluationTask: Task<Void, Never>?
    private var isResolving = false
    private var cancellables = Set<AnyCancellable>()

    static func test(
        connection: ServerConnection,
        accessToken: String? = nil,
        matchingServerID serverID: String,
        isPlex: Bool = false
    ) async throws -> PublicSystemInfo {
        let sessionConfiguration = URLSessionConfiguration.couchfin(isPlex: isPlex).copy() as! URLSessionConfiguration
        sessionConfiguration.timeoutIntervalForRequest = 8
        sessionConfiguration.timeoutIntervalForResource = 12
        sessionConfiguration.waitsForConnectivity = false

        let client = JellyfinClient(
            configuration: .couchfinConfiguration(
                url: connection.url,
                accessToken: accessToken
            ),
            sessionConfiguration: sessionConfiguration,
            sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.couchfin())
        )

        let response = try await client.send(Paths.getPublicSystemInfo)
        let publicInfo = response.value

        if publicInfo.id != serverID {
            throw ErrorMessage(L10n.connectionServerMismatch)
        }

        return publicInfo
    }

    @MainActor
    static func evaluate(
        server: ServerState,
        accessToken: String?,
        context: NetworkConnectionContext
    ) async -> Resolution {
        guard context.isSatisfied else { return .unreachable([]) }

        let candidates = server.serverConnections.filter { $0.matches(context) }
        guard candidates.isNotEmpty else { return .unreachable([]) }
        guard let reachableConnection = await firstReachableConnection(
            in: candidates,
            accessToken: accessToken,
            serverID: server.id,
            isPlex: server.isPlex
        ) else { return .unreachable(candidates) }

        if server.activeServerConnection?.id != reachableConnection.id {
            server.activeServerConnection = reachableConnection
        }

        return .connected(reachableConnection)
    }

    /// Couchfin: probes every address at once, so an address that times out does not hold up one that answers.
    /// Prefers the highest-priority address that answers; once any address answers, waits at most a second
    /// for higher-priority ones still being probed.
    private static func firstReachableConnection(
        in connections: [ServerConnection],
        accessToken: String?,
        serverID: String,
        isPlex: Bool
    ) async -> ServerConnection? {
        let graceIndex = -1

        return await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, connection) in connections.enumerated() {
                group.addTask {
                    await (index, probe(connection, accessToken: accessToken, serverID: serverID, isPlex: isPlex))
                }
            }

            var results = [Bool?](repeating: nil, count: connections.count)
            var isGraceStarted = false

            for await (index, isReachable) in group {
                guard !Task.isCancelled else { break }

                if index == graceIndex {
                    if let best = results.firstIndex(of: true) {
                        group.cancelAll()
                        return connections[best]
                    }
                    continue
                }

                results[index] = isReachable

                for (candidate, result) in results.enumerated() {
                    if result == true {
                        group.cancelAll()
                        return connections[candidate]
                    }

                    if result == nil {
                        if results.contains(true), !isGraceStarted {
                            isGraceStarted = true
                            group.addTask {
                                try? await Task.sleep(for: .seconds(1))
                                return (graceIndex, false)
                            }
                        }
                        break
                    }
                }
            }

            group.cancelAll()
            return nil
        }
    }

    /// Probes without the access token: /System/Info/Public needs none, and a saved address that turns out to
    /// be someone else's server must not receive the user's credentials.
    private static func probe(
        _ connection: ServerConnection,
        accessToken _: String?,
        serverID: String,
        isPlex: Bool
    ) async -> Bool {
        do {
            _ = try await test(
                connection: connection,
                accessToken: nil,
                matchingServerID: serverID,
                isPlex: isPlex
            )
            return true
        } catch {
            // Couchfin: a probe cancelled because another address answered first did not fail.
            guard !Task.isCancelled else { return false }

            logger.info(
                "Server connection probe failed",
                metadata: [
                    "url": .string(connection.url.absoluteString),
                    "error": .string(error.localizedDescription),
                ]
            )
            return false
        }
    }

    @Function(\Action.Cases.start)
    private func _start() {
        guard !isStarted else { return }

        isStarted = true

        let monitor = NWPathMonitor()
        self.monitor = monitor

        monitor.pathUpdateHandler = { [weak self] path in
            Task { [weak self] in
                let newContext = await NetworkConnectionContext(path: path)
                await self?.contextDidUpdate(newContext)
            }
        }
        monitor.start(queue: queue)

        // Couchfin: the network may have changed while the app was away (left home Wi-Fi, VPN turned on).
        Notifications[.applicationWillEnterForeground]
            .publisher
            .sink { [weak self] in
                Task { @MainActor in
                    self?.scheduleConnectionResolution()
                }
            }
            .store(in: &cancellables)
    }

    @Function(\Action.Cases.stop)
    private func _stop() {
        guard isStarted else { return }

        isStarted = false
        evaluationTask?.cancel()
        evaluationTask = nil
        cancellables.removeAll()
        monitor?.cancel()
        monitor = nil
        context = .unavailable
    }

    @Function(\Action.Cases.scheduleConnectionResolution)
    private func _scheduleConnectionResolution() {
        guard isAutoSwitchEnabled else { return }

        evaluationTask?.cancel()
        evaluationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }

            await self?.resolveActiveConnection()
        }
    }

    @Function(\Action.Cases.resolveActiveConnection)
    private func _resolveActiveConnection() async {
        guard !Task.isCancelled, !isResolving, isAutoSwitchEnabled, let userSession else { return }

        isResolving = true
        defer { isResolving = false }

        if context == .unavailable {
            context = await NetworkConnectionContext.current()
        }

        let currentConnection = userSession.server.activeServerConnection
        let resolution = await Self.evaluate(
            server: userSession.server,
            accessToken: userSession.user.accessToken,
            context: context
        )
        guard !Task.isCancelled else { return }

        if case let .connected(reachableConnection) = resolution,
           currentConnection?.id != reachableConnection.id {
            Self.logger.info("Switched server address", metadata: ["url": .string(reachableConnection.url.absoluteString)])
            Notifications[.didChangeServerConnection].post(reachableConnection)
        }

        await _resolutionDidUpdate(resolution)
    }

    @Function(\Action.Cases._resolutionDidUpdate)
    private func __resolutionDidUpdate(_ resolution: Resolution) {
        // no-op, just for state transition
    }

    private func contextDidUpdate(_ context: NetworkConnectionContext) {
        let isSameNetwork = context == self.context
        let didChange = !isSameNetwork && context.isSatisfied
        self.context = context

        if didChange, let connection = userSession?.server.activeServerConnection {
            Notifications[.didChangeServerConnection].post(connection)
        }

        // Couchfin: the path monitor reports the same network every few seconds (a VPN such as Tailscale
        // keeps updating it), and each report probed every address again. Re-check only when the network
        // changed, or while no address answers.
        if isSameNetwork, case .connected = state {
            return
        }

        scheduleConnectionResolution()
    }

    /// Couchfin: with more than one address for the server, always move to one that answers. Upstream left this
    /// behind an experimental setting, so a server with a home and a remote address went offline away from home.
    private var isAutoSwitchEnabled: Bool {
        guard let userSession else { return false }

        return userSession.server.serverConnections.count > 1
    }
}

extension ServerConnectionManager: UserSessionService {

    func willStart(userSession: UserSession) async {
        self.userSession = userSession
        // Stores the server's addresses so they keep stable IDs.
        _ = userSession.server.ensureServerConnections()

        // Couchfin: don't hold launch for an address that times out. A switch that lands later reloads the screens.
        let resolution = Task { await self.resolveActiveConnection() }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await resolution.value }
            group.addTask { try? await Task.sleep(for: .seconds(2.5)) }
            await group.next()
            group.cancelAll()
        }
    }

    func didStart(userSession: UserSession) {
        start()
    }

    func willStop(userSession: UserSession) {
        stop()
    }
}
