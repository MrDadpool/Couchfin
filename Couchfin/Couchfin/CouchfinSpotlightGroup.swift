//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct CouchfinSpotlightGroup: ContentGroup {

    let id = "couchfin-spotlight"
    private let group = PosterGroup(library: RecentlyAddedLibrary())

    var viewModel: PagingLibraryViewModel<RecentlyAddedLibrary> {
        group.viewModel
    }

    var _shouldBeResolved: Bool {
        viewModel.elements.isNotEmpty
    }

    @ContentBuilder
    func body(with viewModel: PagingLibraryViewModel<RecentlyAddedLibrary>) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.cinemaSectionSpacing) {
            if let item = viewModel.elements.elements.first {
                CouchfinSpotlightCard(item: item)
                    .edgePadding(.horizontal)
            }

            group.body(with: viewModel)
        }
    }
}

private struct CouchfinSpotlightCard: View {

    @AppTheme
    private var theme

    @Router
    private var router

    @Namespace
    private var namespace

    let item: ItemEntry

    @ContentBuilder
    var body: some View {
        Button {
            item.libraryDidSelectElement(router: router, in: namespace)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                PosterImage(item: item, type: .landscape, size: .medium)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .withViewContext(.isBackdrop)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.recentlyAdded)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accentColor)

                    Text(item.displayTitle)
                        .font(AppTheme.cinemaTitle)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        if let subtitle = item.subtitle {
                            Text(subtitle)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Label(L10n.details, systemImage: "arrow.right")
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(AppTheme.cinemaSpacing)
            }
            .background(AppTheme.cinemaSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cinemaRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .contextMenu { item.posterContextMenu }
        .accessibilityElement(children: .combine)
    }
}
