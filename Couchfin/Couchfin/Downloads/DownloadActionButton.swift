//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CouchfinKit
import FactoryKit
import JellyfinAPI
import SwiftUI

/// Couchfin: which items show a Download button.
enum DownloadAvailability {

    private static let downloadableTypes: Set<BaseItemKind> = [.movie, .episode, .video, .musicVideo]
    /// Open the season picker instead of downloading one file.
    static let seasonTypes: Set<BaseItemKind> = [.series, .season]

    @MainActor
    static func isAvailable(item: BaseItemDto, mediaSource: MediaSourceInfo?) -> Bool {
        guard let type = item.type, item.isLiveStream != true else { return false }

        if downloadableTypes.contains(type) {
            guard mediaSource != nil else { return false }
        } else if !seasonTypes.contains(type) {
            return false
        }

        // The server's per-user "Allow media downloading" policy.
        let policy = Container.shared.currentUserSession()?.user.data.policy
        return policy?.enableContentDownloading != false
    }

    /// For a poster's menu, where the item's versions are not loaded yet: the sheet loads them.
    @MainActor
    static func isOffered(item: BaseItemDto) -> Bool {
        guard let type = item.type,
              item.isLiveStream != true,
              downloadableTypes.contains(type) || seasonTypes.contains(type)
        else { return false }

        let policy = Container.shared.currentUserSession()?.user.data.policy
        return policy?.enableContentDownloading != false
    }
}

extension DownloadRecord {

    var statusTitle: String {
        switch state {
        case .queued:
            nextRetryAt == nil ? L10n.downloadQueued : L10n.downloadRetrying

        case .downloading:
            fractionCompleted.map { L10n.downloadingProgress($0.formatted(.percent.precision(.fractionLength(0)))) }
                ?? L10n.downloadingProgress("")

        case let .paused(reason):
            switch reason {
            case .user: L10n.downloadPaused
            case .waitingForWiFi: L10n.downloadWaitingForWiFi
            case .lowStorage: L10n.downloadNotEnoughSpace
            case .offline: L10n.downloadWaitingForConnection
            }

        case .failed:
            L10n.downloadFailed

        case .completed:
            L10n.downloaded

        case .removedFromServer:
            L10n.downloadRemovedFromServer
        }
    }

    var statusSystemImage: String {
        switch state {
        case .queued, .downloading: "arrow.down.circle.dotted"
        case .paused: "pause.circle"
        case .failed: "exclamationmark.arrow.circlepath"
        case .completed: "checkmark.circle.fill"
        case .removedFromServer: "exclamationmark.icloud"
        }
    }

    var isCompleted: Bool {
        if case .completed = state {
            true
        } else {
            false
        }
    }

    var isActive: Bool {
        switch state {
        case .queued, .downloading: true
        default: false
        }
    }
}

extension ItemActionButtons {

    struct Download: View {

        @EnvironmentObject
        private var provider: ItemContentGroupProvider

        @ObservedObject
        private var manager = Container.shared.downloadManager()

        private var record: DownloadRecord? {
            provider.item.id.flatMap { manager.record(itemID: $0) }
        }

        @ContentBuilder
        var body: some View {
            Button(
                record?.statusTitle ?? ItemActionButton.download.displayTitle,
                systemImage: record?.statusSystemImage ?? ItemActionButton.download.systemImage
            ) {
                provider.isPresentingDownloadOptions = true
            }
            .isSelected(record?.isCompleted == true)
        }
    }
}
