//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// Couchfin: macOS versions of the view helpers iOS keeps in Swiftfin/Extensions/View/View-iOS.swift
// and tvOS in Swiftfin tvOS/Extensions/View/View-tvOS.swift. Shared views call these names.

extension View {

    @ContentBuilder
    func navigationBarCloseButton(
        disabled: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.close, action: action)
                    .disabled(disabled)
            }
        }
    }

    @ContentBuilder
    func navigationBarMenuButton(
        isLoading: Bool = false,
        isHidden: Bool = false,
        @ContentBuilder
        _ items: @escaping () -> some View
    ) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else if !isHidden {
                    Menu(L10n.options, systemImage: "ellipsis.circle", content: items)
                }
            }
        }
    }

    /// Filters come to the Mac library toolbar in M1 (PLAN.md §3b).
    @ContentBuilder
    func navigationBarFilterDrawer(
        viewModel: FilterViewModel,
        types: [ItemFilterType]
    ) -> some View {
        self
    }

    /// - Important: This does nothing on macOS.
    @ContentBuilder
    func listRowCornerRadius(_ radius: CGFloat) -> some View {
        self
    }
}
