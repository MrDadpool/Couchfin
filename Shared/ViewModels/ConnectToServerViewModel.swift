//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import Get
import JellyfinAPI
import Logging
import OrderedCollections
import Pulse

@MainActor
@Observable
@StatefulObservable
final class ConnectToServerViewModel {

    @CasePathable
    enum Action {

        case addConnection(serverState: ServerState)
        case cancel
        case connect(url: String)
        case searchForServers

        var transition: Transition {
            switch self {
            case .addConnection, .searchForServers: .none
            case .cancel: .to(.initial)
            case .connect: .loop(.connecting)
            }
        }
    }

    enum Event {

        case connected(ServerState)
        case duplicateServer(ServerState)
        case error
    }

    enum State {

        case connecting
        case initial
    }

    let logger = Logger.couchfin()

    private(set) var localServers: OrderedSet<ServerState> = []

    @Function(\Action.Cases.connect)
    private func connectToServer(_ url: String) async throws {
        let formattedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .objectReplacement)
            .trimmingCharacters(in: ["/"])
            .prepending("http://", if: !url.contains("://"))

        guard let parsedURL = URL(string: formattedURL)
        else {
            throw ErrorMessage(L10n.invalidURL)
        }

        var url = parsedURL.normalizedServerConnectionURL ?? parsedURL

        guard url.host != nil else {
            throw ErrorMessage(L10n.invalidURL)
        }

        let client = JellyfinClient(
            configuration: .couchfinConfiguration(url: url),
            sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.couchfin())
        )

        let response: Response<PublicSystemInfo>
        do {
            response = try await client.send(Paths.getPublicSystemInfo)
        } catch {
            try Task.checkCancellation()

            // Couchfin: not Jellyfin or Emby. Try Plex at this address, then at Plex's port if none was given.
            guard let plex = await Self.plexPublicInfo(near: url) else { throw error }

            url = plex.url
            response = plex.response
        }
        try Task.checkCancellation()

        guard let name = response.value.serverName,
              let id = response.value.id
        else {
            logger.critical("Missing server data from network call")
            throw ErrorMessage(L10n.unknownError)
        }

        let connectionURL = processConnectionURL(
            initial: url,
            response: response.response.url
        )

        let newServerState = ServerState(
            urls: [connectionURL],
            currentURL: connectionURL,
            name: name,
            id: id,
            userIDs: []
        )

        // Couchfin: the same server reached at another address (LAN vs Tailscale) used to stop at a
        // sheet and keep using the old saved URL, which fails off the LAN. Add the address that
        // just answered, make it active and continue to sign-in.
        if let existingServer = StoredValues[.Server.servers].first(where: { $0.id == newServerState.id }) {
            try _addConnection(newServerState)
            logger.info("Added connection \(connectionURL.absoluteString) to existing server \(existingServer.name)")
            events.send(.connected(existingServer))
            return
        }

        save(server: newServerState, publicInfo: response.value)

        events.send(.connected(newServerState))
    }

    /// Asks `PlexBridge` for the server's public info, which it builds from Plex's `/identity`.
    private static func plexPublicInfo(near url: URL) async -> (url: URL, response: Response<PublicSystemInfo>)? {
        var candidates = [url]
        if url.port == nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.port = 32400
            if let plexPortURL = components.url {
                candidates.append(plexPortURL)
            }
        }

        for candidate in candidates {
            let client = JellyfinClient(
                configuration: .couchfinConfiguration(url: candidate),
                sessionConfiguration: .couchfin(isPlex: true),
                sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.couchfin())
            )

            if let response = try? await client.send(Paths.getPublicSystemInfo), response.value.isPlex {
                return (candidate, response)
            }
        }

        return nil
    }

    private func processConnectionURL(initial url: URL, response: URL?) -> URL {
        let normalizedURL = url.normalizedServerConnectionURL ?? url

        guard let response else { return normalizedURL }

        if url.scheme != response.scheme ||
            url.host != response.host {
            let newURL = response.absoluteString.trimmingSuffix(
                Paths.getPublicSystemInfo.url?.absoluteString ?? ""
            )
            return URL(string: newURL)?.normalizedServerConnectionURL ?? normalizedURL
        }

        return normalizedURL
    }

    private func save(server: ServerState, publicInfo: PublicSystemInfo) {
        // Couchfin: connection data stored under this server ID by an earlier session (for example
        // a LAN address) outlived the server entry. Re-fetching public info through it went to the
        // old address and waited for a 20 s timeout. Start clean from the address that just
        // answered, and reuse the info it already returned.
        // The server is not saved yet, so everything under its ID is a leftover: wipe it all.
        // The ID comes from the server, so only wipe a well-formed Jellyfin server ID (32 hex
        // digits, optionally dashed) that is not a saved user's ID; never an app or system suite.
        if Self.isWellFormedServerID(server.id),
           !StoredValues[.User.users].contains(where: { $0.id == server.id }),
           let suite = UserDefaults(suiteName: server.id) {
            suite.removeAll()
        }
        StoredValues[.Server.connections(id: server.id)] = []
        StoredValues[.Server.activeConnectionID(id: server.id)] = .empty

        let newServers = StoredValues[.Server.servers]
            .appending(server)

        StoredValues[.Server.servers] = newServers
        StoredValues[.Server.publicInfo(id: server.id)] = publicInfo
    }

    private static func isWellFormedServerID(_ id: String) -> Bool {
        let hex = id.replacing("-", with: "")
        return hex.count == 32 && hex.allSatisfy(\.isHexDigit)
    }

    @Function(\Action.Cases.addConnection)
    private func _addConnection(_ server: ServerState) throws {
        guard let existingServer = StoredValues[.Server.servers].first(where: { $0.id == server.id }) else {
            logger.critical("Could not find server to add new url")
            throw ErrorMessage("An internal error has occurred")
        }

        var connections = existingServer.ensureServerConnections()

        let normalizedURL = server.currentURL.normalizedServerConnectionURL ?? server.currentURL

        let connection = connections.first { $0.url == normalizedURL } ?? {
            let connection = ServerConnection(
                id: UUID().uuidString,
                name: normalizedURL.absoluteString,
                url: normalizedURL,
                interface: .any,
                priority: connections.count
            )
            connections.append(connection)
            return connection
        }()

        existingServer.serverConnections = connections

        existingServer.activeServerConnection = connection
        Notifications[.didChangeServerConnection].post(connection)
    }

    @Function(\Action.Cases.searchForServers)
    private func _searchForServers() async {
        do {
            for try await server in JellyfinClient.discover() {
                guard !Task.isCancelled else { return }

                localServers.append(
                    ServerState(
                        urls: [server.url],
                        currentURL: server.url,
                        name: server.name,
                        id: server.id,
                        userIDs: []
                    )
                )
            }
        } catch {
            guard !Task.isCancelled else { return }

            logger.error("Local server discovery failed: \(error.localizedDescription)")
        }
    }
}
