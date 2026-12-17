//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

extension URL {

    init?(string: String?) {
        guard let string else { return nil }

        self.init(string: string)
    }

    static let couchfinGithub: URL = URL(string: "https://github.com/MrDadpool/Couchfin")!

    static let couchfinGithubLicense: URL = URL(string: "https://github.com/MrDadpool/Couchfin/blob/main/LICENSE.md")!

    /// Couchfin: source of the LGPL player library (Libmpv.xcframework) at the released version.
    static let couchfinPlayerLibrarySource: URL = URL(string: "https://github.com/DadMadeAnApp/MPVUI/tree/0.11.0-lgpl.1")!

    static let couchfinPlayerRebuildGuide: URL =
        URL(string: "https://github.com/MrDadpool/Couchfin/blob/main/Documentation/couchfin-player-source.md")!

    static let couchfinGithubIssues: URL = URL(string: "https://github.com/MrDadpool/Couchfin/issues")!

    static let couchfinUpstreamGithub: URL = URL(string: "https://github.com/jellyfin/Swiftfin")!

    static let jellyfinDocsBackup: URL = URL(string: "https://jellyfin.org/docs/general/administration/backup-and-restore/")!

    static let jellyfinDocsDevices: URL = URL(string: "https://jellyfin.org/docs/general/server/devices")!

    static let jellyfinDocsTasks: URL = URL(string: "https://jellyfin.org/docs/general/server/tasks")!

    static let jellyfinDocsUsers: URL = URL(string: "https://jellyfin.org/docs/general/server/users")!

    static let jellyfinDocsTroubleshooting: URL = URL(string: "https://jellyfin.org/docs/general/administration/troubleshooting")!

    static let jellyfinDocsManagingUsers: URL = URL(string: "https://jellyfin.org/docs/general/server/users/adding-managing-users")!

    static let jellyfinDocsPlugins: URL = URL(string: "https://jellyfin.org/docs/general/server/plugins/index.html")!

    static let jellyfinDocsPluginRepositories: URL =
        URL(string: "https://jellyfin.org/docs/general/server/plugins/index.html#repositories")!

    /// doesn't have `?` but doesn't matter
    var pathAndQuery: String? {
        path + (query ?? "")
    }

    var components: URLComponents? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)
    }

    var normalizedServerConnectionURL: URL? {
        guard var components else { return nil }

        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()

        if components.path.isNotEmpty {
            components.path = components.path.trimmingSuffix("/")
        }

        return components.url
    }
}
