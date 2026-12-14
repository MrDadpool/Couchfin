//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import JellyfinAPI

struct NextUpLibrary: BaseItemKindLibrary {

    struct Environment: WithDefaultValue {

        var enableRewatching: Bool
        var maxNextUp: TimeInterval

        static let `default`: Self = .init(
            enableRewatching: Defaults[.Customization.Home.resumeNextUp],
            maxNextUp: Defaults[.Customization.Home.maxNextUp]
        )
    }

    let libraryItemTypes: [BaseItemKind] = [.episode]
    let parent: TitledLibraryParent = .init(displayTitle: L10n.nextUp, id: "next-up")

    func shouldRefreshForUserDataChange(environment: Environment) -> Bool {
        true
    }

    func retrievePage(
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = Paths.GetNextUpParameters()
        parameters.enableRewatching = environment.enableRewatching
        parameters.enableUserData = true
        parameters.fields = PosterSubtitleField.itemFields
        parameters.limit = pageState.pageSize
        parameters.startIndex = pageState.pageOffset

        if environment.maxNextUp > 0 {
            parameters.nextUpDateCutoff = Date.now.addingTimeInterval(-environment.maxNextUp)
        }

        let request = Paths.getNextUp(parameters: parameters)
        let response = try await pageState.userSession.client.send(request)
        let hidden = Set(Defaults[.Customization.hiddenNextUpItemIDs])

        // Couchfin: page offsets still count hidden rows (see `LibraryPageState.progress`).
        return try pageState.items(from: response).filter { patch in
            patch.value.id.map { !hidden.contains($0) } ?? true
        }
    }

    func includes(_ element: ItemEntry, environment: Environment) -> Bool {
        !NextUpHiddenItems.contains(element.id.itemID)
    }
}

/// Couchfin: neither Jellyfin nor Emby can remove an episode from Next Up, so hidden episodes are kept per
/// user on this device. Next Up moves on to the next episode once one is played, so a show reappears when
/// you watch it again.
enum NextUpHiddenItems {

    /// Oldest entries drop off past this, so the list cannot grow without end.
    private static let limit = 500

    static func contains(_ itemID: String) -> Bool {
        Defaults[.Customization.hiddenNextUpItemIDs].contains(itemID)
    }

    @MainActor
    static func hide(_ itemID: String) {
        var ids = Defaults[.Customization.hiddenNextUpItemIDs]
        guard !ids.contains(itemID) else { return }

        ids.append(itemID)
        Defaults[.Customization.hiddenNextUpItemIDs] = Array(ids.suffix(limit))
        Notifications[.couchfinNextUpItemHidden].post(itemID)
    }
}
