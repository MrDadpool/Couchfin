//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

extension ItemActionButtons {

    /// Couchfin: streaming quality (bitrate) and size (resolution) for the Play button, on movie, series
    /// and episode pages. The player has the same choices while playing.
    struct Quality: View {

        @AdaptiveLayout
        private var viewLayout

        @EnvironmentObject
        private var provider: ItemContentGroupProvider

        @Default(.VideoPlayer.Playback.appMaximumBitrate)
        private var appMaximumBitrate

        @Default(.VideoPlayer.Playback.appMaximumResolution)
        private var appMaximumResolution

        @ViewContextContains(.isInMenu)
        private var isInMenu

        private var supportedBitrates: [PlaybackBitrate] {
            provider.playbackIntent?.mediaSource?.supportedBitrates ?? []
        }

        private var isVideo: Bool {
            provider.playbackIntent?.mediaSource?.videoStreams?.isNotEmpty == true
        }

        @ContentBuilder
        var body: some View {
            Menu(
                ItemActionButton.quality.displayTitle,
                systemImage: ItemActionButton.quality.systemImage
            ) {
                if supportedBitrates.isNotEmpty {
                    let bitrate = provider.playbackIntent?.configuration.requestedBitrate ?? appMaximumBitrate

                    Picker(
                        selection: Binding(
                            get: { bitrate },
                            set: { provider.select(.bitrate($0)) }
                        )
                    ) {
                        ForEach(supportedBitrates, id: \.rawValue) { bitrate in
                            Text(bitrate.displayTitle(isVideo: isVideo))
                                .tag(bitrate)
                        }
                    } label: {
                        Text(L10n.playbackQuality)
                        Text(bitrate.displayTitle(isVideo: isVideo))
                    }
                    .pickerStyle(.menu)
                }

                if isVideo {
                    let resolution = provider.playbackIntent?.configuration.maxResolution ?? appMaximumResolution

                    Picker(
                        selection: Binding(
                            get: { resolution },
                            set: { provider.select(.resolution($0)) }
                        )
                    ) {
                        ForEach(PlaybackResolution.allCases, id: \.rawValue) { resolution in
                            Text(resolution.displayTitle)
                                .tag(resolution)
                        }
                    } label: {
                        Text(L10n.resolution)
                        Text(resolution.displayTitle)
                    }
                    .pickerStyle(.menu)
                }
            }
            .if(!isInMenu && viewLayout.isLarge) { menu in
                menu.menuStyle(.button)
            }
        }
    }
}
