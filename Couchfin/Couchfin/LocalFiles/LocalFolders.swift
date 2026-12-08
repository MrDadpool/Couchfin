//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Couchfin: a folder in the On This Device browser.
///
/// Videos in Couchfin's own folder keep their real nesting. Videos picked from elsewhere (iCloud Drive,
/// other apps) are grouped by the folder they sit in, one level, shown at the top.
enum LocalFolderID: Hashable {

    case root
    /// A folder inside Couchfin's Documents, as a path relative to it ("Anime/Frieren").
    case documents(String)
    /// The folder outside Couchfin that holds picked files, as an absolute path.
    case external(String)
    /// A folder the person added, or a folder inside it as a path relative to it ("" is the added folder).
    case source(id: String, path: String)
}

struct LocalFolderSummary: Identifiable, Hashable {

    enum Location {

        case couchfin
        case iCloudDrive
        case otherLocation
        case addedFolder
    }

    let id: LocalFolderID
    let name: String
    let location: Location
    /// Videos in this folder and all folders inside it.
    let videoCount: Int
    let unwatchedCount: Int
}

struct LocalFolderContents {

    let folders: [LocalFolderSummary]
    let files: [LocalMediaFile]
}

extension LocalFolderID {

    @MainActor
    var name: String {
        switch self {
        case .root:
            L10n.onThisDevice
        case let .documents(path), let .external(path):
            (path as NSString).lastPathComponent
        case let .source(id, path):
            path.isEmpty
                ? LocalMediaLibrary.shared.folderSource(id: id)?.name ?? L10n.folders
                : (path as NSString).lastPathComponent
        }
    }

    /// The added folder this is, when it is the top of one (not a folder inside it).
    var addedFolderID: String? {
        if case let .source(id, path) = self, path.isEmpty {
            return id
        }
        return nil
    }
}

extension LocalMediaLibrary {

    /// The folder a file is listed in.
    func folderID(of file: LocalMediaFile) -> LocalFolderID {
        switch file.location {
        case let .documents(relativePath):
            let parent = (relativePath as NSString).deletingLastPathComponent
            return parent.isEmpty ? .root : .documents(parent)

        case .bookmark:
            guard let path = file.lastKnownPath else { return .root }

            return .external((path as NSString).deletingLastPathComponent)

        case let .folder(sourceID, relativePath):
            return .source(id: sourceID, path: (relativePath as NSString).deletingLastPathComponent)
        }
    }

    func contents(of folder: LocalFolderID) -> LocalFolderContents {
        let placed = files.map { (file: $0, folder: folderID(of: $0)) }

        let files = placed
            .filter { $0.folder == folder }
            .map(\.file)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

        var groups: [LocalFolderID: [LocalMediaFile]] = [:]

        for entry in placed {
            guard let child = childFolder(of: folder, containing: entry.folder) else { continue }

            groups[child, default: []].append(entry.file)
        }

        // Added folders show at the top level even before (or without) any videos.
        if folder == .root {
            for source in folderSources {
                let id = LocalFolderID.source(id: source.id, path: "")
                if groups[id] == nil {
                    groups[id] = []
                }
            }
        }

        let folders = groups
            .map { id, files in
                LocalFolderSummary(
                    id: id,
                    name: id.name,
                    location: location(of: id),
                    videoCount: files.count,
                    unwatchedCount: files.count { progress[$0.id]?.isWatched != true }
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        return LocalFolderContents(folders: folders, files: files)
    }

    /// The folder directly inside `parent` on the way to `folder`, or nil when `folder` is not below `parent`.
    private func childFolder(of parent: LocalFolderID, containing folder: LocalFolderID) -> LocalFolderID? {
        switch (parent, folder) {
        case let (.root, .documents(path)):
            return path.split(separator: "/").first.map { .documents(String($0)) }

        case (.root, .external):
            return folder

        case let (.documents(parentPath), .documents(path)):
            guard path.hasPrefix(parentPath + "/") else { return nil }

            let rest = path.dropFirst(parentPath.count + 1)
            return rest.split(separator: "/").first.map { .documents(parentPath + "/" + $0) }

        case let (.root, .source(id, _)):
            return .source(id: id, path: "")

        case let (.source(parentID, parentPath), .source(id, path)) where parentID == id:
            let rest: Substring
            if parentPath.isEmpty {
                rest = Substring(path)
            } else {
                guard path.hasPrefix(parentPath + "/") else { return nil }

                rest = path.dropFirst(parentPath.count + 1)
            }
            return rest.split(separator: "/").first.map {
                .source(id: id, path: parentPath.isEmpty ? String($0) : parentPath + "/" + $0)
            }

        default:
            return nil
        }
    }

    private func location(of folder: LocalFolderID) -> LocalFolderSummary.Location {
        if case .source = folder {
            return .addedFolder
        }
        guard case let .external(path) = folder else { return .couchfin }

        return path.contains("/Mobile Documents/com~apple~CloudDocs") ? .iCloudDrive : .otherLocation
    }
}
