//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Serves a Plex server's `JellyfinClient` session in-process: every request it makes is answered by
/// `PlexBridge` instead of going to the network as a Jellyfin request.
///
/// Install it only in the session configuration of a client for a Plex server (`URLSessionConfiguration.plexBridge`).
public final class PlexBridgeURLProtocol: URLProtocol, @unchecked Sendable {

    // Set once in `startLoading`; read on the loading thread.
    private var bridgeTask: Task<Void, Never>?
    private var loadingThread: Thread?

    override public class func canInit(with request: URLRequest) -> Bool {
        guard let scheme = request.url?.scheme?.lowercased() else { return false }

        return scheme == "http" || scheme == "https"
    }

    override public class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override public func startLoading() {
        let request = request
        loadingThread = Thread.current

        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bridgeRequest = PlexBridgeRequest(
            method: request.httpMethod ?? "GET",
            url: url,
            headers: request.allHTTPHeaderFields ?? [:],
            body: request.httpBody ?? request.httpBodyStream.map(Self.read)
        )

        // URL loading owns this object; the task only calls back through the loading thread.
        let owner = WeakOwner(value: self)
        bridgeTask = Task.detached {
            let response = await PlexBridge.shared.handle(bridgeRequest)
            guard !Task.isCancelled else { return }

            owner.value?.deliver(response, for: url)
        }
    }

    override public func stopLoading() {
        bridgeTask?.cancel()
        bridgeTask = nil
    }

    /// URL loading wants its client called on the thread that started loading.
    private func deliver(_ response: PlexBridgeResponse, for url: URL) {
        let box = Delivery(response: response, url: url)

        if let loadingThread, loadingThread != Thread.current {
            perform(#selector(deliverBox(_:)), on: loadingThread, with: box, waitUntilDone: false)
        } else {
            deliverBox(box)
        }
    }

    @objc
    private func deliverBox(_ box: Delivery) {
        guard bridgeTask != nil else { return }

        var headers = box.response.headers
        headers["Content-Length"] = String(box.response.body.count)

        guard let httpResponse = HTTPURLResponse(
            url: box.url,
            statusCode: box.response.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
        if box.response.body.isNotEmpty {
            client?.urlProtocol(self, didLoad: box.response.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    private final class Delivery: NSObject, @unchecked Sendable {

        let response: PlexBridgeResponse
        let url: URL

        init(response: PlexBridgeResponse, url: URL) {
            self.response = response
            self.url = url
        }
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }

            data.append(buffer, count: count)
        }
        return data
    }
}

/// A weak reference the bridge task can carry. URL loading owns the protocol object and calls it on its
/// loading thread, which `deliver` returns to.
private struct WeakOwner: @unchecked Sendable {

    weak var value: PlexBridgeURLProtocol?
}

public extension URLSessionConfiguration {

    /// A copy of `base` whose requests are answered by `PlexBridge`.
    static func plexBridge(from base: URLSessionConfiguration) -> URLSessionConfiguration {
        let configuration = base.copy() as! URLSessionConfiguration
        configuration.protocolClasses = [PlexBridgeURLProtocol.self] + (configuration.protocolClasses ?? [])
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }
}
