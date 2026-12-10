//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct WebDAVCredentials: Hashable, Sendable {

    let username: String
    let password: String
}

/// One item in a WebDAV folder listing.
struct WebDAVEntry: Hashable, Identifiable, Sendable {

    let url: URL
    let name: String
    let isFolder: Bool
    let size: Int64?
    let modified: Date?

    var id: URL {
        url
    }

    var isVideo: Bool {
        !isFolder && LocalMediaLibrary.videoExtensions.contains(url.pathExtension.lowercased())
    }
}

enum WebDAVError: LocalizedError {

    case unauthorized
    case notWebDAV
    case unreachable(Error?)

    var errorDescription: String? {
        switch self {
        case .unauthorized: L10n.shareSignInFailed
        case .notWebDAV: L10n.shareNotWebDAV
        case .unreachable: L10n.shareConnectionFailed
        }
    }
}

/// Lists WebDAV folders (PROPFIND, depth 1) and reads byte ranges of files. Basic and Digest sign-in are
/// answered through URLSession's authentication challenges, so the password is only sent when asked for.
final class WebDAVClient: NSObject, URLSessionTaskDelegate, Sendable {

    let credentials: WebDAVCredentials?

    init(credentials: WebDAVCredentials?) {
        self.credentials = credentials
    }

    private static let propfindBody = Data("""
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:">
      <d:prop>
        <d:displayname/>
        <d:resourcetype/>
        <d:getcontentlength/>
        <d:getlastmodified/>
      </d:prop>
    </d:propfind>
    """.utf8)

    /// The folder's contents, folders first, then by name. The folder itself is left out.
    func list(_ folder: URL) async throws -> [WebDAVEntry] {
        let folder = folder.withTrailingSlash

        var request = URLRequest(url: folder, timeoutInterval: 20)
        request.httpMethod = "PROPFIND"
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.propfindBody

        let (data, response) = try await send(request)

        switch response.statusCode {
        case 207:
            break
        case 401, 403:
            throw WebDAVError.unauthorized
        default:
            throw WebDAVError.notWebDAV
        }

        let entries = WebDAVResponseParser.parse(data, baseURL: folder)
        let folderPath = folder.standardizedDirectoryPath

        return entries
            .filter { $0.url.standardizedDirectoryPath != folderPath }
            .sorted {
                if $0.isFolder != $1.isFolder {
                    return $0.isFolder
                }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    /// Reads `length` bytes from `offset`, with the file's total size when the server reports it.
    func read(_ file: URL, offset: UInt64, length: Int) async throws -> (data: Data, totalLength: UInt64?) {
        var request = URLRequest(url: file, timeoutInterval: 20)
        request.setValue("bytes=\(offset)-\(offset + UInt64(max(length, 1)) - 1)", forHTTPHeaderField: "Range")

        let (data, response) = try await send(request)

        switch response.statusCode {
        case 206:
            let total = (response.value(forHTTPHeaderField: "Content-Range"))
                .flatMap { $0.split(separator: "/").last }
                .flatMap { UInt64($0) }
            return (data, total)

        case 200 where offset == 0:
            // No range support: the whole file came back. Only acceptable from the start.
            return (data.prefix(length), UInt64(data.count))

        case 401, 403:
            throw WebDAVError.unauthorized

        default:
            throw WebDAVError.unreachable(nil)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request, delegate: self)
            guard let response = response as? HTTPURLResponse else { throw WebDAVError.notWebDAV }

            return (data, response)
        } catch let error as WebDAVError {
            throw error
        } catch {
            throw WebDAVError.unreachable(error)
        }
    }

    // MARK: - URLSessionTaskDelegate

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        switch challenge.protectionSpace.authenticationMethod {
        case NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest:
            // One try: a second challenge means the password was refused. Default handling with no
            // credential lets the 401 through, so it reads as a sign-in failure rather than a cancel.
            guard let credentials, challenge.previousFailureCount == 0 else {
                return (.performDefaultHandling, nil)
            }

            return (.useCredential, URLCredential(user: credentials.username, password: credentials.password, persistence: .none))

        default:
            return (.performDefaultHandling, nil)
        }
    }
}

// MARK: - Multistatus parsing

/// Reads a PROPFIND multistatus response. Namespaces are resolved, so `D:` and `d:` prefixes both work.
private final class WebDAVResponseParser: NSObject, XMLParserDelegate {

    private let baseURL: URL
    private var entries: [WebDAVEntry] = []

    private var href: String?
    private var displayName: String?
    private var isCollection = false
    private var contentLength: Int64?
    private var lastModified: Date?
    private var text = ""

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    private init(baseURL: URL) {
        self.baseURL = baseURL
    }

    static func parse(_ data: Data, baseURL: URL) -> [WebDAVEntry] {
        let delegate = WebDAVResponseParser(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        text = ""

        switch elementName {
        case "response":
            href = nil
            displayName = nil
            isCollection = false
            contentLength = nil
            lastModified = nil

        case "collection":
            isCollection = true

        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)

        switch elementName {
        case "href":
            href = value
        case "displayname":
            displayName = value.nilIfBlank
        case "getcontentlength":
            contentLength = Int64(value)
        case "getlastmodified":
            lastModified = Self.dateFormatter.date(from: value)
        case "response":
            appendEntry()
        default:
            break
        }

        text = ""
    }

    private func appendEntry() {
        // Hrefs are usually absolute paths, sometimes full URLs; both resolve against the folder.
        guard let href, let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }

        let fallbackName = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        let name = displayName ?? fallbackName
        guard name.isNotEmpty, !name.hasPrefix(".") else { return }

        entries.append(WebDAVEntry(
            url: isCollection ? url.withTrailingSlash : url,
            name: name,
            isFolder: isCollection,
            size: isCollection ? nil : contentLength,
            modified: lastModified
        ))
    }
}

// MARK: - URL helpers

extension URL {

    var withTrailingSlash: URL {
        absoluteString.hasSuffix("/") ? self : URL(string: absoluteString + "/") ?? self
    }

    /// The decoded path with exactly one trailing slash, for comparing a folder with its own listing entry.
    fileprivate var standardizedDirectoryPath: String {
        let path = path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "/" + path
    }
}
