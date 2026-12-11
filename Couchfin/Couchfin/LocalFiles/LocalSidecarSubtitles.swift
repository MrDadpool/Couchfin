//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import Foundation
import JellyfinAPI

/// Subtitle files next to a device or share video (`Movie.en.srt`, `Movie.eng.forced.ass`), as external tracks.
/// mpv opens them only when picked, and the English-first subtitle rules rank them with the file's own tracks.
enum LocalSidecarSubtitles {

    /// Subtitle files in the video's folder. Needs read access to the folder: Couchfin's own Documents folder
    /// and added folders have it; a single file picked in the Files app does not, so it finds none.
    /// The folder is listed off the main thread (a slow drive or a large folder must not stall the player).
    static func streams(forVideoAt url: URL, after existing: [MediaStream]) async -> [MediaStream] {
        let folder = url.deletingLastPathComponent()
        let names = await Task.detached(priority: .userInitiated) {
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        }.value

        let matches = SidecarSubtitles.matches(
            forVideo: url.lastPathComponent,
            siblings: names,
            folderVideos: names.filter { LocalMediaLibrary.videoExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
        )

        return streams(for: matches, after: existing) { folder.appendingPathComponent($0).absoluteString }
    }

    /// Subtitle files listed with a share video's folder. Delivered from the share like the video itself.
    nonisolated static func streams(for file: ShareFile, after existing: [MediaStream]) -> [MediaStream] {
        let matches = SidecarSubtitles.matches(
            forVideo: file.entry.name,
            siblings: file.folderSubtitles.map(\.name),
            folderVideos: file.folderVideos.map(\.name)
        )
        let urls = Dictionary(file.folderSubtitles.map { ($0.name, $0.url) }, uniquingKeysWith: { first, _ in first })

        return streams(for: matches, after: existing) { urls[$0]?.absoluteString }
    }

    /// Numbered after the file's own streams so indexes never collide.
    private nonisolated static func streams(
        for matches: [SidecarSubtitleMatch],
        after existing: [MediaStream],
        deliveryURL: (String) -> String?
    ) -> [MediaStream] {
        var nextIndex = (existing.compactMap(\.index).max() ?? -1) + 1

        return matches.compactMap { match in
            guard let url = deliveryURL(match.fileName) else { return nil }

            var stream = MediaStream()
            stream.type = .subtitle
            stream.index = nextIndex
            stream.codec = match.codec
            stream.language = match.language
            stream.title = match.title
            stream.displayTitle = displayTitle(for: match)
            stream.isForced = match.isForced
            stream.isHearingImpaired = match.isHearingImpaired
            stream.isDefault = match.isDefault
            stream.isExternal = true
            stream.isTextSubtitleStream = true
            stream.deliveryMethod = .external
            stream.deliveryURL = url
            nextIndex += 1
            return stream
        }
    }

    /// "English", "English (Forced)", "English SDH - Signs & Songs", or the file name when it names nothing.
    private nonisolated static func displayTitle(for match: SidecarSubtitleMatch) -> String {
        var parts: [String] = []

        if let language = match.language {
            parts.append(Locale.current.localizedString(forIdentifier: language) ?? language)
        }
        if match.isHearingImpaired {
            parts.append("SDH")
        }

        var title = parts.joined(separator: " ")

        if let extra = match.title {
            title = title.isEmpty ? extra : "\(title) - \(extra)"
        }
        if title.isEmpty {
            title = (match.fileName as NSString).deletingPathExtension
        }
        if match.isForced {
            title += " (\(L10n.forced))"
        }
        return title
    }
}
