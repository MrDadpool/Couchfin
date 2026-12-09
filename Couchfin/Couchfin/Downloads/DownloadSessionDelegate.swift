//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import Foundation

/// What a background download task carries in `taskDescription`, so tasks can be matched to records
/// after a relaunch.
struct DownloadTaskTag: Codable, Equatable {

    var key: DownloadKey
    /// File extension to use when the server does not suggest one. `nil` means take it from the response.
    var fallbackExtension: String

    var encoded: String? {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }

    init(key: DownloadKey, fallbackExtension: String) {
        self.key = key
        self.fallbackExtension = fallbackExtension
    }

    init?(_ description: String?) {
        guard let data = description?.data(using: .utf8),
              let tag = try? JSONDecoder().decode(Self.self, from: data) else { return nil }

        self = tag
    }
}

/// Background `URLSession` delegate. URLSession deletes the downloaded file when
/// `didFinishDownloadingTo` returns, so the file is moved into place here, synchronously, before the
/// result is handed to `DownloadManager` on the main actor.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

    enum Event {

        case progress(DownloadKey, received: Int64, expected: Int64?)
        /// `relativePath` is relative to the user's download folder.
        case finished(DownloadKey, relativePath: String)
        case failed(DownloadKey, message: String, resumeData: Data?, statusCode: Int?)
        case cancelled(DownloadKey, resumeData: Data?)
        case allEventsDelivered
    }

    private let rootURL: URL
    private let lock = NSLock()
    private var _handler: (@MainActor (Event) -> Void)?
    /// Tasks whose file was stored, so their completion is not reported as a failure.
    private var finishedTasks: Set<Int> = []

    init(rootURL: URL) {
        self.rootURL = rootURL
    }

    var handler: (@MainActor (Event) -> Void)? {
        get { lock.withLock { _handler } }
        set { lock.withLock { _handler = newValue } }
    }

    private func send(_ event: Event) {
        let handler = handler
        Task { @MainActor in handler?(event) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let tag = DownloadTaskTag(downloadTask.taskDescription) else { return }

        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        send(.progress(tag.key, received: totalBytesWritten, expected: expected))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let tag = DownloadTaskTag(downloadTask.taskDescription), tag.key.isSafeForPaths else { return }

        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0

        guard (200 ..< 300).contains(statusCode) else {
            // Completion reports the failure with this status code.
            return
        }

        let suggestedExtension = (downloadTask.response?.suggestedFilename as NSString?)?.pathExtension ?? ""
        // Server-supplied: only a short alphanumeric extension is used in the file name.
        let fileExtension = DownloadPathSafety.safeFileExtension(
            suggestedExtension,
            fallback: DownloadPathSafety.safeFileExtension(tag.fallbackExtension, fallback: "mkv")
        )
        let relativePath = "\(tag.key.itemID)/media.\(fileExtension)"

        let directory = rootURL
            .appending(path: tag.key.serverID, directoryHint: .isDirectory)
            .appending(path: tag.key.userID, directoryHint: .isDirectory)
        let destination = directory.appending(path: relativePath, directoryHint: .notDirectory)

        do {
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }

            try fileManager.moveItem(at: location, to: destination)

            lock.withLock { _ = finishedTasks.insert(downloadTask.taskIdentifier) }
            send(.finished(tag.key, relativePath: relativePath))
        } catch {
            send(.failed(tag.key, message: error.localizedDescription, resumeData: nil, statusCode: nil))
            lock.withLock { _ = finishedTasks.insert(downloadTask.taskIdentifier) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let tag = DownloadTaskTag(task.taskDescription) else { return }

        let wasFinished = lock.withLock { finishedTasks.remove(task.taskIdentifier) != nil }
        guard !wasFinished else { return }

        let statusCode = (task.response as? HTTPURLResponse)?.statusCode

        if let error = error as? URLError {
            let resumeData = error.downloadTaskResumeData

            if error.code == .cancelled {
                send(.cancelled(tag.key, resumeData: resumeData))
            } else {
                send(.failed(tag.key, message: error.localizedDescription, resumeData: resumeData, statusCode: statusCode))
            }
            return
        }

        if let error {
            send(.failed(tag.key, message: error.localizedDescription, resumeData: nil, statusCode: statusCode))
            return
        }

        // No error but no stored file: the server answered with a non-2xx status.
        let code = statusCode ?? 0
        send(.failed(tag.key, message: HTTPURLResponse.localizedString(forStatusCode: code), resumeData: nil, statusCode: code))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        send(.allEventsDelivered)
    }
}
