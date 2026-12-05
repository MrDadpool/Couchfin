//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension ItemView {

    struct CompactSimpleHeaderContentGroup: ContentGroup {

        let id: String = ItemView.Component.header
        let provider: ItemContentGroupProvider

        func body(with viewModel: Empty) -> Body {
            Body(provider: provider)
        }

        struct Body: View {

            @ObservedObject
            var provider: ItemContentGroupProvider

            @StoredValue(.User.itemViewAttributes)
            private var attributes

            @Environment(\.frameForParentView)
            private var frameForParentView

            /// Couchfin: in a short window, such as iPhone Duo closed and on its side, a full width
            /// image pushes the title and Play below the screen. Keep it to under half the height.
            private var maxImageHeight: CGFloat {
                guard let navigation = frameForParentView[.navigationStack], navigation.frame.height > 0 else {
                    return .infinity
                }

                return navigation.frame.height * 0.45
            }

            private var headerImageDisplayType: PosterDisplayType {
                provider.item.preferredPosterDisplayType == .portrait ? .landscape : provider.item.preferredPosterDisplayType
            }

            @ContentBuilder
            private var content: some View {
                PosterImage(
                    item: provider.item,
                    type: headerImageDisplayType,
                    contentMode: .fit
                )
                .frame(maxWidth: headerImageDisplayType == .square ? 400 : .infinity, maxHeight: maxImageHeight)
                .subtleShadow()

                // Couchfin: title and actions move as one, below the fold in tabletop.
                VStack(spacing: 10) {
                    VStack(alignment: .center, spacing: 5) {
                        if let parentID = provider.item.parentRootID, let parentTitle = provider.item.parentTitle {
                            ParentButton(title: parentTitle, id: parentID)
                        }

                        Text(provider.item.displayTitle)
                            .font(.title2)
                            .fontWeight(.semibold)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)

                        MetadataHStack(item: provider.item)
                    }

                    ItemView.ActionBar(provider: provider)
                        .frame(maxWidth: 300)
                }
                .avoidingFold()
            }

            @ContentBuilder
            private var peopleContent: some View {
                HStack(alignment: .bottom, spacing: 12) {
                    PosterImage(
                        item: provider.item,
                        type: .portrait,
                        contentMode: .fit
                    )
                    .frame(width: 130)
                    .subtleShadow()

                    Text(provider.item.displayTitle)
                        .font(.title2)
                        .lineLimit(4)
                        .fontWeight(.semibold)
                        .padding(.bottom, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 300)
            }

            @ContentBuilder
            var body: some View {
                VStack(spacing: 10) {
                    switch provider.item.type {
                    case .person, .musicArtist:
                        VStack(spacing: 10) {
                            peopleContent

                            ItemView.ActionBar(provider: provider)
                                .frame(maxWidth: 300)
                        }
                        .avoidingFold()

                    default:
                        content
                    }

                    Divider()

                    ItemView.Description(item: provider.item)

                    ItemView.AttributesHStack(
                        attributes: attributes,
                        item: provider.item,
                        selectedMediaSource: provider.playbackIntent?.mediaSource,
                        alignment: .leading
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.secondary)
                }
                .focusSection()
                .edgePadding()
                .frame(maxWidth: .infinity)
            }
        }
    }
}
